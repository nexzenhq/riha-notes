package expo.modules.rihaink

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Updates the app from its GitHub releases. Android itself refuses an APK that is not signed with
 * the same key as the installed app, so a wrong or tampered file can never replace it.
 */
object Updates {
  private const val RELEASES = "https://github.com/nexzenhq/riha-notes/releases"
  private const val WORK = "app-update"
  private const val WITHOUT_BACKUP = "withoutBackup"
  private val EVERY_MS = TimeUnit.HOURS.toMillis(24)
  /** Long enough for someone who only switched apps to come back first. */
  private val AWAY_MS = TimeUnit.MINUTES.toMillis(5)

  class Release(val version: String, val size: Long) {
    val url get() = "$RELEASES/download/v$version/RihaNotes-$version.apk"
  }

  /** What became of an install that did not simply replace the running app. */
  sealed interface Outcome {
    /** Android wants the person to confirm in a screen of its own. */
    class Ask(val screen: Intent) : Outcome
    class Failed(val message: String) : Outcome
  }

  private val downloading = Mutex()
  private val running = Mutex()

  private fun prefs(context: Context) = context.getSharedPreferences("updates", Context.MODE_PRIVATE)
  private fun folder(context: Context) = File(context.cacheDir, "updates")
  private fun installed(context: Context) = context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty()

  fun isNewer(version: String, than: String): Boolean {
    fun parts(v: String) = v.split('.').map { it.toIntOrNull() ?: 0 }
    val a = parts(version); val b = parts(than)
    for (i in 0 until maxOf(a.size, b.size)) {
      val order = (a.getOrNull(i) ?: 0).compareTo(b.getOrNull(i) ?: 0)
      if (order != 0) return order > 0
    }
    return false
  }

  /**
   * The newest release, or null when this is it. Reads a small file that every release has, as
   * GitHub's API only answers 60 times an hour for everyone who shares an internet address.
   */
  suspend fun newer(context: Context): Release? = withContext(Dispatchers.IO) {
    val c = URL("$RELEASES/latest/download/latest.json").openConnection() as HttpURLConnection
    c.connectTimeout = 20_000; c.readTimeout = 20_000
    val latest = try {
      when (c.responseCode) {
        200 -> parse(c.inputStream.bufferedReader().readText())
        // Nothing is released yet.
        404 -> null
        else -> throw IOException("GitHub answered ${c.responseCode}")
      }
    } finally { c.disconnect() }
    latest?.takeIf { isNewer(it.version, installed(context)) }.also { if (it == null) folder(context).deleteRecursively() }
  }

  /** Reads what `.github/workflows/release.yml` writes. */
  fun parse(text: String): Release = try {
    JSONObject(text).run { Release(getString("version"), getLong("size")) }
  } catch (e: JSONException) { throw IOException("GitHub sent something else", e) }

  /** Downloads a release, unless that was done before. [progress] goes from 0 to 1. */
  suspend fun download(context: Context, release: Release, progress: (Double) -> Unit = {}): File = downloading.withLock {
    withContext(Dispatchers.IO) {
      val target = File(folder(context), "${PageStore.safe(release.version)}.apk")
      if (target.length() == release.size) return@withContext target
      folder(context).deleteRecursively(); folder(context).mkdirs()
      val temp = File(target.path + ".tmp")
      val c = URL(release.url).openConnection() as HttpURLConnection
      c.connectTimeout = 20_000; c.readTimeout = 60_000
      try {
        if (c.responseCode != 200) throw IOException("GitHub answered ${c.responseCode}")
        c.inputStream.use { input -> temp.outputStream().use { out ->
          val buffer = ByteArray(1 shl 16)
          var done = 0L; var told = 0L
          while (true) {
            currentCoroutineContext().ensureActive()
            val n = input.read(buffer); if (n < 0) break
            out.write(buffer, 0, n); done += n
            if (done - told > release.size / 100) { told = done; progress(done.toDouble() / release.size) }
          }
        } }
      } finally { c.disconnect() }
      if (temp.length() != release.size || !temp.renameTo(target)) throw IOException("The download did not finish")
      target
    }
  }

  fun mayInstall(context: Context) = context.packageManager.canRequestPackageInstalls()

  /** Android's switch that lets this app install updates. */
  fun permissionScreen(context: Context) = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))

  /** Hands the APK to Android. When that works, Android closes the app, so this only returns if something else happened. */
  @SuppressLint("RequestInstallPackagesPolicy")
  suspend fun install(context: Context, apk: File): Outcome = withContext(Dispatchers.IO) {
    PageStore.flush()
    val installer = context.packageManager.packageInstaller
    installer.mySessions.forEach { runCatching { installer.abandonSession(it.sessionId) } }
    val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
      setAppPackageName(context.packageName)
      setSize(apk.length())
      if (Build.VERSION.SDK_INT >= 31) setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
    }
    val id = installer.createSession(params)
    val action = "${context.packageName}.UPDATE_$id"
    val answer = CompletableDeferred<Outcome>()
    val receiver = object : BroadcastReceiver() {
      override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val screen = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_INTENT, Intent::class.java)
        answer.complete(
          if (status == PackageInstaller.STATUS_PENDING_USER_ACTION && screen != null) Outcome.Ask(screen)
          else Outcome.Failed(if (status == PackageInstaller.STATUS_FAILURE_STORAGE) "There is not enough free space to update" else "Android did not install the update"),
        )
      }
    }
    ContextCompat.registerReceiver(context, receiver, IntentFilter(action), ContextCompat.RECEIVER_NOT_EXPORTED)
    try {
      installer.openSession(id).use { session ->
        session.openWrite("app.apk", 0, apk.length()).use { out -> apk.inputStream().use { it.copyTo(out) }; session.fsync(out) }
        // Mutable, as Android adds the result to it.
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        session.commit(PendingIntent.getBroadcast(context, id, Intent(action).setPackage(context.packageName), flags).intentSender)
      }
      answer.await()
    } finally { context.unregisterReceiver(receiver) }
  }

  // region Automatic

  /**
   * Plans the next automatic update, or none when [mode] is `never`. `backedUp` only updates after a
   * Google Drive backup. `always` also does so while logged out of Drive.
   */
  fun plan(context: Context, mode: String) {
    val work = WorkManager.getInstance(context)
    if (mode == "never") { work.cancelUniqueWork(WORK); return }
    // Planning anew would stop it halfway.
    if (running.isLocked) return
    val due = if (prefs(context).getBoolean("waiting", false)) 0 else prefs(context).getLong("checkedAt", 0) + EVERY_MS - System.currentTimeMillis()
    work.enqueueUniqueWork(WORK, ExistingWorkPolicy.REPLACE, OneTimeWorkRequestBuilder<UpdateWorker>()
      .setInputData(workDataOf(WITHOUT_BACKUP to (mode == "always")))
      .setInitialDelay(due.coerceIn(AWAY_MS, EVERY_MS), TimeUnit.MILLISECONDS)
      .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.UNMETERED).setRequiresBatteryNotLow(true).build())
      .setBackoffCriteria(BackoffPolicy.LINEAR, 15, TimeUnit.MINUTES)
      .build())
  }

  /** Installing closes the app, so never while someone can see it. */
  private fun visible() = ActivityManager.RunningAppProcessInfo().also(ActivityManager::getMyMemoryState).importance <=
    ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE

  /**
   * False when it has to try again soon. Android or Play Protect may want a person to agree to a
   * version nobody has scanned yet. Then "Update now" is the way, and this tries again in a day.
   */
  suspend fun automatic(context: Context, withoutBackup: Boolean): Boolean = running.withLock {
    PageStore.init(context)
    val release = newer(context)
    val canBeSilent = Build.VERSION.SDK_INT >= 31 && mayInstall(context) && (withoutBackup || DriveBackup.isOn(context))
    val go = release != null && canBeSilent
    prefs(context).edit().putLong("checkedAt", System.currentTimeMillis()).putBoolean("waiting", go).apply()
    if (release == null || !go) return@withLock true
    val apk = download(context, release)
    if (visible()) return@withLock false
    // Last, so that it holds everything written until now. Always a new one, which also shows that Drive works.
    if (DriveBackup.isOn(context) && !DriveBackup.backUp(context, onlyIfChanged = false)) return@withLock false
    if (visible()) return@withLock false
    prefs(context).edit().putBoolean("waiting", false).commit()
    install(context, apk)
    true
  }
  // endregion

  class UpdateWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = try {
      if (automatic(applicationContext, inputData.getBoolean(WITHOUT_BACKUP, false))) Result.success() else again()
    } catch (e: DriveProblem) {
      // No backup, no update. The app says what is wrong with Drive the next time it opens.
      Result.failure()
    } catch (e: IOException) { again() }

    private fun again() = if (runAttemptCount < 5) Result.retry() else Result.failure()
  }
}
