package expo.modules.rihaink

import android.accounts.Account
import android.content.Context
import android.net.Uri
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.auth.api.identity.RevokeAccessRequest
import com.google.android.gms.common.api.Scope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlin.random.Random

/** Something only the user can fix. The message is shown to them. */
class DriveProblem(message: String) : IOException(message)

/**
 * Backs everything up to a "Riha Notes" folder in the user's own Google Drive. Each page, picture and
 * PDF is stored there once, and each backup is a [Backup.Snapshot] that lists the files it needs, so
 * a backup only uploads what changed. The permission only covers files this app made. Google ties the login to the package name and signing key, so there
 * is no secret in the app.
 */
object DriveBackup {
  private const val API = "https://www.googleapis.com/drive/v3"
  private const val FOLDER = "Riha Notes"
  private const val FOLDER_TYPE = "application/vnd.google-apps.folder"
  private const val DAYS_KEPT = 5
  /** Google advises one plain request up to this size. Small enough to hold in memory. */
  private const val SMALL = 5L * 1024 * 1024
  private const val AT_ONCE = 8
  private const val WORK = "drive-backup"
  private val EVERY_MS = TimeUnit.HOURS.toMillis(24)
  /** Lets the app open or save first. Short, as some tablets stop background work soon after an app is put away. */
  private val SETTLE_MS = TimeUnit.SECONDS.toMillis(30)
  private val scopes = listOf(Scope("https://www.googleapis.com/auth/drive.file"))

  /** What a file in Drive is. Backups were single zips up to version 1.0.4, and those can still be restored. */
  private const val ZIP = "backup"
  private const val SNAPSHOT = "snapshot"
  private const val CONTENT = "file"

  class Saved(val id: String, val at: Long, val size: Long, val notes: Int, val mine: Boolean, val zip: Boolean = false) {
    fun toMap() = mapOf("id" to id, "at" to at.toDouble(), "size" to size.toDouble(), "notes" to notes)
  }

  private val running = Mutex()

  // region Login

  private fun prefs(context: Context) = context.getSharedPreferences("drive", Context.MODE_PRIVATE)
  private fun email(context: Context) = prefs(context).getString("email", null)
  fun isOn(context: Context) = email(context) != null
  private fun account(context: Context) = email(context)?.let { Account(it, "com.google") }

  /**
   * Tells backups of this install from those of others, which are never reused or cleaned up. It is
   * kept out of Android's own backup, or a new device would take over the ID of one still in use.
   */
  private fun install(context: Context): String {
    val file = File(context.noBackupFilesDir, "install")
    if (file.exists()) return file.readText()
    val id = prefs(context).getString("install", null) ?: UUID.randomUUID().toString()
    file.writeText(id)
    prefs(context).edit().remove("install").apply()
    return id
  }

  fun status(context: Context) = prefs(context).let {
    mapOf("email" to it.getString("email", null), "lastAt" to it.getLong("lastAt", 0).toDouble(), "problem" to it.getString("problem", null))
  }

  fun request(context: Context): AuthorizationRequest =
    AuthorizationRequest.builder().setRequestedScopes(scopes).apply { account(context)?.let(::setAccount) }.build()

  /** Remembers who logged in. */
  suspend fun connected(context: Context, token: String) = withContext(Dispatchers.IO) {
    val email = json("GET", "$API/about?fields=user(emailAddress)", token).getJSONObject("user").getString("emailAddress")
    // Another account has none of the earlier backups, so it starts from scratch.
    prefs(context).edit().apply { if (email != email(context)) { remove("lastAt"); remove("state") } }
      .putString("email", email).remove("problem").apply()
  }

  suspend fun disconnect(context: Context) {
    WorkManager.getInstance(context).cancelUniqueWork(WORK)
    val account = account(context)
    prefs(context).edit().remove("email").remove("problem").remove("lastAt").remove("state").apply()
    // Offline, Google keeps the permission. It can also be removed in the Google account.
    if (account != null) runCatching {
      Identity.getAuthorizationClient(context).revokeAccess(RevokeAccessRequest.builder().setAccount(account).setScopes(scopes).build()).await()
    }
  }

  private suspend fun token(context: Context): String {
    val result = Identity.getAuthorizationClient(context).authorize(request(context)).await()
    return result.accessToken?.takeIf { !result.hasResolution() } ?: throw DriveProblem("Log in to Google Drive again")
  }

  /** Tokens last about an hour, and a cached one may have run out. */
  private suspend fun <T> withToken(context: Context, block: suspend (String) -> T): T {
    val token = token(context)
    return try { block(token) } catch (e: ExpiredToken) {
      Identity.getAuthorizationClient(context).clearToken(ClearTokenRequest.builder().setToken(token).build()).await()
      try { block(token(context)) } catch (e: ExpiredToken) { throw DriveProblem("Log in to Google Drive again") }
    }
  }
  // endregion

  // region Schedule

  private fun libraryFile(context: Context) = File(context.filesDir, "riha/library.json")

  /**
   * Keeps a copy of the library where the background job can read it, and plans that job. Two
   * SQLite libraries must never open the same database, so the job cannot read it from there.
   */
  fun plan(context: Context, library: String) {
    if (email(context) == null) return
    val file = libraryFile(context).apply { parentFile?.mkdirs() }
    val temp = File(file.parentFile, "library.json.tmp")
    temp.writeText(library)
    temp.renameTo(file)
    if (running.isLocked) return
    val due = prefs(context).getLong("lastAt", 0) + EVERY_MS - System.currentTimeMillis()
    val job = OneTimeWorkRequestBuilder<DriveBackupWorker>()
      .setInitialDelay(due.coerceIn(SETTLE_MS, EVERY_MS), TimeUnit.MILLISECONDS)
      .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.UNMETERED).setRequiresBatteryNotLow(true).build())
      .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.MINUTES)
      .build()
    WorkManager.getInstance(context).enqueueUniqueWork(WORK, ExistingWorkPolicy.REPLACE, job)
  }

  /** Changes whenever the library or any file in it does. */
  private fun state(library: String) = Backup.files().map { Triple(it.name, it.length(), it.lastModified()) }.toSet().hashCode() * 31 + library.hashCode()

  private fun notes(library: String) = JSONObject(library).getJSONArray("items").let { items ->
    (0 until items.length()).count { items.getJSONObject(it).getString("kind") == "document" }
  }

  /**
   * Uploads what changed since the last backup. With [onlyIfChanged], does nothing when that one is
   * still current. False if there is no copy of the library to back up yet.
   */
  suspend fun backUp(context: Context, onlyIfChanged: Boolean): Boolean = running.withLock {
    withContext(Dispatchers.IO) {
      // The background job may run without the rest of the app.
      PageStore.init(context)
      val library = libraryFile(context).takeIf { it.exists() }?.readText() ?: return@withContext false
      val notes = notes(library)
      // An empty library is a new device, not something worth keeping.
      if (notes == 0) return@withContext true
      PageStore.flush()
      val state = state(library)
      if (onlyIfChanged && prefs(context).getInt("state", 0) == state) return@withContext true
      val used = try {
        withToken(context) { upload(context, it, library, notes) }
      } catch (e: DriveProblem) {
        prefs(context).edit().putString("problem", e.message).apply()
        throw e
      }
      prefs(context).edit().putLong("lastAt", System.currentTimeMillis()).putInt("state", state).remove("problem").apply()
      // The new backup is safe by now, so failing to tidy up is no failure.
      try { withToken(context) { tidy(context, it, used) } } catch (e: IOException) {}
      true
    }
  }

  /** Removes backups that are too old, then the files that no remaining one needs. */
  private suspend fun tidy(context: Context, token: String, used: Set<String>) {
    val mine = list(context, token).filter { it.mine }
    val old = outdated(mine).toSet()
    old.forEach { delete(token, it.id) }
    val stored = stored(context, token)
    if (stored.all { it.id in used }) return
    val needed = used + mine.filter { it !in old && !it.zip }.flatMap { snapshot(token, it.id).entries.map { e -> e.id } }
    stored.filter { it.id !in needed }.forEach { delete(token, it.id) }
  }

  /** Everything but the newest backup of each of the last days that have one. */
  fun outdated(backups: List<Saved>): List<Saved> {
    val day = SimpleDateFormat("yyyy-MM-dd", Locale.US)
    val newest = backups.sortedByDescending { it.at }.distinctBy { day.format(Date(it.at)) }.take(DAYS_KEPT).toSet()
    return backups.filter { it !in newest }
  }
  // endregion

  // region Drive

  suspend fun backups(context: Context) = withContext(Dispatchers.IO) { withToken(context) { list(context, it) } }

  /** Downloads a backup, puts its files in place and returns its library JSON. */
  suspend fun restore(context: Context, id: String): String? = withContext(Dispatchers.IO) {
    val temp = File(context.cacheDir, "restore").apply { deleteRecursively(); mkdirs() }
    try {
      withToken(context) { token ->
        val kind = json("GET", "$API/files/${Uri.encode(id)}?fields=appProperties", token).getJSONObject("appProperties").getString("kind")
        // Complete first, so a lost connection cannot leave half a backup unpacked.
        if (kind == ZIP) {
          val zip = File(temp, "backup.zip")
          download(token, id, zip)
          Backup.read(zip.inputStream(), File(temp, "files"))
        } else {
          val snapshot = snapshot(token, id)
          PageStore.flush()
          // A new login retries this block, and then the files that already arrived are kept.
          Backup.missing(snapshot).distinctBy { it.hash }.filter { File(temp, it.hash).length() != it.size }
            .together { download(token, it.id, File(temp, it.hash)) }
          Backup.place(snapshot, temp)
          snapshot.library
        }
      }
    } finally { temp.deleteRecursively() }
  }

  private suspend fun download(token: String, id: String, target: File) = patiently {
    request("GET", "$API/files/${Uri.encode(id)}?alt=media", token) { c -> target.outputStream().use { c.inputStream.copyTo(it) } }
  }

  private suspend fun delete(token: String, id: String) = patiently { request("DELETE", "$API/files/${Uri.encode(id)}", token) {} }

  private suspend fun snapshot(token: String, id: String): Backup.Snapshot {
    val text = patiently { request("GET", "$API/files/${Uri.encode(id)}?alt=media", token) { it.inputStream.bufferedReader().readText() } }
    return Backup.Snapshot.parse(text) ?: throw IOException("This backup is damaged")
  }

  private fun has(key: String, value: String) = "appProperties has { key='$key' and value='$value' }"

  private suspend fun files(token: String, query: String, fields: String): List<JSONObject> {
    val out = ArrayList<JSONObject>()
    var next = ""
    do {
      val url = "$API/files?q=${Uri.encode("$query and trashed=false")}&orderBy=createdTime%20desc&pageSize=1000&fields=${Uri.encode("nextPageToken,files($fields)")}"
      val page = patiently { json("GET", if (next.isEmpty()) url else "$url&pageToken=${Uri.encode(next)}", token) }
      page.getJSONArray("files").let { for (i in 0 until it.length()) out.add(it.getJSONObject(i)) }
      next = page.optString("nextPageToken")
    } while (next.isNotEmpty())
    return out
  }

  private suspend fun list(context: Context, token: String): List<Saved> {
    val me = install(context)
    return files(token, "(${has("kind", ZIP)} or ${has("kind", SNAPSHOT)})", "id,createdTime,size,appProperties").map { f ->
      val extra = f.getJSONObject("appProperties")
      Saved(
        f.getString("id"), java.time.Instant.parse(f.getString("createdTime")).toEpochMilli(),
        extra.optString("size").toLongOrNull() ?: f.optLong("size"), extra.optString("notes").toIntOrNull() ?: 0,
        extra.optString("install") == me, extra.optString("kind") == ZIP,
      )
    }
  }

  private class Stored(val id: String, val hash: String)

  /** Files this install uploaded before. The hash is Google's own, so it is what Drive really holds. */
  private suspend fun stored(context: Context, token: String) =
    files(token, "${has("kind", CONTENT)} and ${has("install", install(context))}", "id,sha256Checksum").map { Stored(it.getString("id"), it.optString("sha256Checksum")) }

  private suspend fun folder(token: String, name: String, parent: String = "root"): String {
    val within = if (parent == "root") "" else " and '$parent' in parents"
    files(token, "name='$name' and mimeType='$FOLDER_TYPE'$within", "id").firstOrNull()?.let { return it.getString("id") }
    val about = JSONObject().put("name", name).put("mimeType", FOLDER_TYPE).put("parents", JSONArray().put(parent))
    return json("POST", "$API/files?fields=id", token, about).getString("id")
  }

  /** Uploads files Drive does not have yet, then the snapshot that lists them all. Returns the IDs of its files. */
  private suspend fun upload(context: Context, token: String, library: String, notes: Int): Set<String> {
    val me = install(context)
    val known = ConcurrentHashMap<String, String>()
    stored(context, token).forEach { known[it.hash] = it.id }
    val top = folder(token, FOLDER)
    val inside = folder(token, Backup.FILES, top)
    val entries = Backup.files().together { file ->
      // A page may be saved again or deleted meanwhile, so small files are read just once.
      val bytes = try { if (file.length() <= SMALL) file.readBytes() else null } catch (e: FileNotFoundException) { return@together null }
      val hash = Backup.hash(bytes?.inputStream() ?: file.inputStream())
      val id = known[hash] ?: run {
        val about = JSONObject().put("name", hash).put("parents", JSONArray().put(inside))
          .put("appProperties", JSONObject().put("kind", CONTENT).put("install", me))
        val sent = patiently { if (bytes != null) send(token, about, bytes, "application/octet-stream") else sendLarge(token, about, file) }
        if (sent.getString("sha256Checksum") != hash) throw IOException("${file.name} did not arrive as it was")
        sent.getString("id").also { known[hash] = it }
      }
      Backup.Entry(Backup.path(file), hash, bytes?.size?.toLong() ?: file.length(), id)
    }.filterNotNull()
    val now = Date()
    val about = JSONObject().put("name", "Backup ${SimpleDateFormat("yyyy-MM-dd HH.mm", Locale.US).format(now)}.json").put("parents", JSONArray().put(top))
      .put("appProperties", JSONObject().put("kind", SNAPSHOT).put("install", me).put("notes", notes.toString()).put("size", entries.sumOf { it.size }.toString()))
    val snapshot = Backup.Snapshot(now.time, library, entries).toJson().toByteArray()
    patiently { send(token, about, snapshot, "application/json") }
    return entries.map { it.id }.toSet()
  }

  private const val UPLOAD = "https://www.googleapis.com/upload/drive/v3/files?fields=id,sha256Checksum&uploadType="

  /** Description and content in one request. */
  private fun send(token: String, about: JSONObject, content: ByteArray, type: String): JSONObject {
    val edge = "riha-${UUID.randomUUID()}"
    val head = "--$edge\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$about\r\n--$edge\r\nContent-Type: $type\r\n\r\n".toByteArray()
    val tail = "\r\n--$edge--".toByteArray()
    val c = open("POST", "${UPLOAD}multipart", token)
    c.doOutput = true
    c.setFixedLengthStreamingMode(head.size + content.size + tail.size)
    c.setRequestProperty("Content-Type", "multipart/related; boundary=$edge")
    c.outputStream.use { it.write(head); it.write(content); it.write(tail) }
    return finish(c) { JSONObject(it.inputStream.bufferedReader().readText()) }
  }

  private fun sendLarge(token: String, about: JSONObject, file: File): JSONObject {
    val target = request("POST", "${UPLOAD}resumable", token, about) { it.getHeaderField("Location") }
    val c = open("PUT", target, token)
    c.doOutput = true
    c.setFixedLengthStreamingMode(file.length())
    c.setRequestProperty("Content-Type", "application/octet-stream")
    file.inputStream().use { input -> c.outputStream.use { input.copyTo(it) } }
    return finish(c) { JSONObject(it.inputStream.bufferedReader().readText()) }
  }

  /** Runs a few at a time, and stops when the job is cancelled. */
  private suspend fun <A, B> List<A>.together(task: suspend (A) -> B): List<B> = coroutineScope {
    val gate = Semaphore(AT_ONCE)
    map { async { gate.withPermit { task(it) } } }.awaitAll()
  }

  /** Google asks apps that send many requests to slow down, and to try again when it is busy. */
  private suspend fun <T> patiently(task: () -> T): T {
    repeat(5) { attempt ->
      currentCoroutineContext().ensureActive()
      try { return task() } catch (e: Busy) { delay((1000L shl attempt) + Random.nextLong(1000)) }
    }
    return task()
  }

  private class Busy(code: Int) : IOException("Google Drive is busy ($code)")
  private class ExpiredToken : IOException("Token expired")

  private fun open(method: String, url: String, token: String) = (URL(url).openConnection() as HttpURLConnection).apply {
    requestMethod = method
    connectTimeout = 20_000; readTimeout = 60_000
    setRequestProperty("Authorization", "Bearer $token")
  }

  private fun json(method: String, url: String, token: String, body: JSONObject? = null) =
    request(method, url, token, body) { JSONObject(it.inputStream.bufferedReader().readText()) }

  private fun <T> request(method: String, url: String, token: String, body: JSONObject? = null, read: (HttpURLConnection) -> T): T {
    val c = open(method, url, token)
    if (body != null) {
      c.doOutput = true
      c.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
      c.outputStream.use { it.write(body.toString().toByteArray()) }
    }
    return finish(c, read)
  }

  private fun <T> finish(c: HttpURLConnection, read: (HttpURLConnection) -> T): T = try {
    val code = c.responseCode
    if (code in 200..299) read(c) else {
      val reason = c.errorStream?.bufferedReader()?.readText().orEmpty()
      throw when {
        code == 401 -> ExpiredToken()
        "storageQuotaExceeded" in reason -> DriveProblem("Your Google Drive is full")
        code == 429 || code >= 500 || "ateLimitExceeded" in reason -> Busy(code)
        else -> IOException("Google Drive did not accept that ($code)")
      }
    }
  } finally { c.disconnect() }
  // endregion
}

class DriveBackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
  override suspend fun doWork(): Result = try {
    DriveBackup.backUp(applicationContext, onlyIfChanged = true)
    Result.success()
  } catch (e: DriveProblem) {
    // Retrying cannot help. The app says so the next time it opens.
    Result.failure()
  } catch (e: IOException) {
    if (runAttemptCount < 5) Result.retry() else Result.failure()
  }
}
