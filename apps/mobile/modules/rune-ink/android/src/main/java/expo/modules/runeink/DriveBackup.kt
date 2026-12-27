package expo.modules.runeink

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
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.TimeUnit

/** Something only the user can fix. The message is shown to them. */
class DriveProblem(message: String) : IOException(message)

/**
 * Backs everything up to a "Rune Note" folder in the user's own Google Drive. The permission only
 * covers files this app made. Google ties the login to the package name and signing key, so there
 * is no secret in the app.
 */
object DriveBackup {
  private const val API = "https://www.googleapis.com/drive/v3"
  private const val FOLDER = "Rune Note"
  private const val FOLDER_TYPE = "application/vnd.google-apps.folder"
  private const val DAYS_KEPT = 5
  private const val WORK = "drive-backup"
  private val EVERY_MS = TimeUnit.HOURS.toMillis(24)
  /** Lets the app open or save first. Short, as some tablets stop background work soon after an app is put away. */
  private val SETTLE_MS = TimeUnit.SECONDS.toMillis(30)
  private val scopes = listOf(Scope("https://www.googleapis.com/auth/drive.file"))

  class Saved(val id: String, val at: Long, val size: Long, val notes: Int, val mine: Boolean) {
    fun toMap() = mapOf("id" to id, "at" to at.toDouble(), "size" to size.toDouble(), "notes" to notes)
  }

  private val running = Mutex()

  // region Login

  private fun prefs(context: Context) = context.getSharedPreferences("drive", Context.MODE_PRIVATE)
  private fun email(context: Context) = prefs(context).getString("email", null)
  private fun account(context: Context) = email(context)?.let { Account(it, "com.google") }

  /** Tells backups of this install from those of an earlier one, which are never cleaned up. */
  private fun install(context: Context) = prefs(context).getString("install", null)
    ?: UUID.randomUUID().toString().also { prefs(context).edit().putString("install", it).apply() }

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
  private suspend fun <T> withToken(context: Context, block: (String) -> T): T {
    val token = token(context)
    return try { block(token) } catch (e: ExpiredToken) {
      Identity.getAuthorizationClient(context).clearToken(ClearTokenRequest.builder().setToken(token).build()).await()
      try { block(token(context)) } catch (e: ExpiredToken) { throw DriveProblem("Log in to Google Drive again") }
    }
  }
  // endregion

  // region Schedule

  private fun libraryFile(context: Context) = File(context.filesDir, "rune/library.json")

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

  /** Uploads a backup. With [onlyIfChanged], does nothing when the last one is still current. */
  suspend fun backUp(context: Context, onlyIfChanged: Boolean) = running.withLock {
    withContext(Dispatchers.IO) {
      // The background job may run without the rest of the app.
      PageStore.init(context)
      val library = libraryFile(context).takeIf { it.exists() }?.readText() ?: return@withContext
      val notes = notes(library)
      // An empty library is a new device, not something worth keeping.
      if (notes == 0) { if (onlyIfChanged) return@withContext else throw DriveProblem("There are no notes to back up yet") }
      PageStore.flush()
      val state = state(library)
      if (onlyIfChanged && prefs(context).getInt("state", 0) == state) return@withContext
      val zip = File(context.cacheDir, "drive.runebackup")
      try {
        Backup.write(zip, library)
        withToken(context) { upload(context, it, zip, notes) }
        prefs(context).edit().putLong("lastAt", System.currentTimeMillis()).putInt("state", state).remove("problem").apply()
      } catch (e: DriveProblem) {
        prefs(context).edit().putString("problem", e.message).apply()
        throw e
      } finally { zip.delete() }
      // The new backup is safe by now, so failing to tidy up is no failure.
      runCatching {
        withToken(context) { token -> outdated(list(context, token).filter { it.mine }).forEach { request("DELETE", "$API/files/${Uri.encode(it.id)}", token) {} } }
      }
    }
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

  /** Downloads a backup, unpacks it and returns its library JSON. */
  suspend fun restore(context: Context, id: String): String? = withContext(Dispatchers.IO) {
    val file = File(context.cacheDir, "restore.runebackup")
    try {
      // Complete first, so a lost connection cannot leave half a backup unpacked.
      withToken(context) { token ->
        request("GET", "$API/files/${Uri.encode(id)}?alt=media", token) { c -> file.outputStream().use { c.inputStream.copyTo(it) } }
      }
      Backup.read(file.inputStream())
    } finally { file.delete() }
  }

  private fun list(context: Context, token: String): List<Saved> {
    val query = Uri.encode("appProperties has { key='kind' and value='backup' } and trashed=false")
    val fields = Uri.encode("files(id,createdTime,size,appProperties)")
    val files = json("GET", "$API/files?q=$query&orderBy=createdTime%20desc&pageSize=100&fields=$fields", token).getJSONArray("files")
    val me = install(context)
    return List(files.length()) {
      val f = files.getJSONObject(it); val extra = f.getJSONObject("appProperties")
      Saved(
        f.getString("id"), java.time.Instant.parse(f.getString("createdTime")).toEpochMilli(), f.optLong("size"),
        extra.optString("notes").toIntOrNull() ?: 0, extra.optString("install") == me,
      )
    }
  }

  private fun folder(token: String): String {
    val query = Uri.encode("name='$FOLDER' and mimeType='$FOLDER_TYPE' and trashed=false")
    val found = json("GET", "$API/files?q=$query&fields=files(id)", token).getJSONArray("files")
    if (found.length() > 0) return found.getJSONObject(0).getString("id")
    return json("POST", "$API/files?fields=id", token, JSONObject().put("name", FOLDER).put("mimeType", FOLDER_TYPE)).getString("id")
  }

  private fun upload(context: Context, token: String, zip: File, notes: Int) {
    val name = "Rune Note ${SimpleDateFormat("yyyy-MM-dd HH.mm", Locale.US).format(Date())}.runebackup"
    val about = JSONObject().put("name", name).put("parents", org.json.JSONArray().put(folder(token)))
      .put("appProperties", JSONObject().put("kind", "backup").put("install", install(context)).put("notes", notes.toString()))
    val target = request("POST", "https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable", token, about) { it.getHeaderField("Location") }
    val c = open("PUT", target, token)
    c.doOutput = true
    c.setFixedLengthStreamingMode(zip.length())
    c.setRequestProperty("Content-Type", "application/octet-stream")
    zip.inputStream().use { input -> c.outputStream.use { input.copyTo(it) } }
    finish(c) {}
  }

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
