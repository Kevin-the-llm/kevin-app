package io.github.kevin_the_llm.kevin

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.app.SearchManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.AudioManager
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.RemoteException
import android.provider.MediaStore
import android.util.Log
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread

/* What both windows of the app can do on the phone for Kevin (see
 * lib/music.dart): music in YouTube Music, directions in a maps app, an
 * app's page in a store (lib/app_card_view.dart), timers and alarms in the
 * clock app (PhoneClock.kt), the flashlight, Do Not Disturb and brightness
 * (PhoneSettings.kt), calls (PhoneContacts.kt), and the lock of the phone. Each call answers
 * null when it worked, or a short word for what went wrong. These answer with
 * data: "photo", with a photo from the camera or photos from the gallery,
 * "files" and "pdfPages", with files and pages (PhoneFiles.kt), "position",
 * with where the phone is (PhonePosition.kt), and "phoneBook" and "pickLine",
 * with the contacts and the line that the person picked. */
open class KevinActivity : FlutterActivity() {
    /* True while the person unlocks the phone for the panel. */
    protected var unlocking = false

    private val clock by lazy { PhoneClock(this) }
    private val settings by lazy { PhoneSettings(this) }
    private val contacts by lazy { PhoneContacts(this) }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.kevin_the_llm.kevin/music")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "play" -> result.success(play(call.argument<String>("search") ?: ""))
                    "key" -> result.success(key(call.argument<String>("action") ?: ""))
                    "store" -> result.success(store(
                        call.argument<String>("store") ?: "", call.argument<String>("id") ?: ""))
                    "navigate" -> result.success(navigate(
                        call.argument<String>("to") ?: "", call.argument<String>("mode") ?: ""))
                    "showPlace" -> result.success(showPlace(
                        call.argument<Double>("latitude") ?: 0.0,
                        call.argument<Double>("longitude") ?: 0.0,
                        call.argument<String>("name") ?: ""))
                    "call" -> result.success(call(call.argument<String>("number") ?: ""))
                    "phoneBook" -> phoneBook(result)
                    "pickLine" -> contacts.pick(
                        call.argument<String>("title") ?: "",
                        call.argument<List<String>>("lines") ?: emptyList()) { result.success(it) }
                    "callContact" -> result.success(
                        contacts.call(call.argument<String>("number") ?: ""))
                    "dialContact" -> result.success(
                        contacts.dial(call.argument<String>("number") ?: ""))
                    "position" -> position(call.argument<Boolean>("mayAsk") ?: false, result)
                    "timer" -> clock.setTimer(
                        call.argument<Int>("seconds") ?: 0,
                        call.argument<String>("label") ?: "") { result.success(it) }
                    "alarm" -> clock.setAlarm(
                        call.argument<Int>("hour") ?: 0,
                        call.argument<Int>("minute") ?: 0,
                        call.argument<String>("label") ?: "") { result.success(it) }
                    "cancelAlarm" -> clock.cancelAlarm(
                        call.argument<String>("which") ?: "only") { result.success(it) }
                    "cancelAlarmAt" -> clock.cancelAlarmAt(
                        call.argument<Int>("hour") ?: 0,
                        call.argument<Int>("minute") ?: 0) { result.success(it) }
                    "changeAlarm" -> clock.changeAlarm(
                        call.argument<Int>("oldHour") ?: 0,
                        call.argument<Int>("oldMinute") ?: 0,
                        call.argument<Int>("hour") ?: 0,
                        call.argument<Int>("minute") ?: 0) { result.success(it) }
                    "cancelTimer" -> clock.cancelTimer { result.success(it) }
                    "flashlight" -> result.success(
                        settings.flashlight(call.argument<Boolean>("isOn") ?: false))
                    "doNotDisturb" -> settings.doNotDisturb(
                        call.argument<Boolean>("isOn") ?: false) { result.success(it) }
                    "brightness" -> result.success(
                        settings.brightness(call.argument<String>("value") ?: ""))
                    "locked" -> result.success(
                        (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isDeviceLocked)
                    "unlock" -> {
                        unlocking = true
                        (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager)
                            .requestDismissKeyguard(this, null)
                        result.success(null)
                    }
                    "photo" -> photo(call.argument<String>("from") ?: "gallery", result)
                    "files" -> pickFiles(result)
                    "pdfPages" -> pdfPages(
                        call.argument<ByteArray>("pdf") ?: ByteArray(0),
                        call.argument<Int>("most") ?: 0, result)
                    "frame" -> frame(call.argument<String>("path") ?: "", result)
                    "openApp" -> {
                        startActivity(Intent(this, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(null)
                    }
                    "version" -> result.success(appVersion())
                    "report" -> result.success(report(call.argument<String>("address") ?: ""))
                    "web" -> result.success(web(call.argument<String>("address") ?: ""))
                    "tellKevinTasks" -> {
                        tellKevinTasks()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        clock.onResume()
    }

    /* Kevin Tasks gets its news from home now, so that a reminder for in five
     * minutes rings on time. It can take seconds, so nobody waits for it. */
    private fun tellKevinTasks() {
        val resolver = applicationContext.contentResolver
        thread {
            try {
                // "Unstable": with the plain client, a crash there would end this app too.
                resolver.acquireUnstableContentProviderClient(KEVIN_TASKS_SYNC)
                    ?.use { it.call("sync", null, null) }
            } catch (e: RemoteException) {
                Log.w("Kevin", "Kevin Tasks stopped while it got its news")
            } catch (e: RuntimeException) {
                // It is signed with another key, or failed.
                Log.w("Kevin", "Kevin Tasks did not get its news: ${e.javaClass.simpleName}")
            }
        }
    }

    /* The version people see on the settings page, like "3.6.3". */
    private fun appVersion(): String? {
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, 0)
        }
        return info.versionName
    }

    /* Android's standard "play from search": YouTube Music finds the best
     * match and plays it. Android Auto and voice helpers use the same. */
    private fun play(search: String): String? {
        if (search.isBlank()) return "empty"
        val intent = Intent(MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH).apply {
            setPackage(YOUTUBE_MUSIC)
            putExtra(SearchManager.QUERY, search)
            putExtra(MediaStore.EXTRA_MEDIA_FOCUS, "vnd.android.cursor.item/*")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(intent)
            pressPlayWhenLoaded()
            null
        } catch (e: ActivityNotFoundException) {
            "missing"
        }
    }

    /* Turn-by-turn directions from here to `to`, in Kevin Maps, or in Google
     * Maps on a phone without it. Both know the same link, and find the place
     * from the words, like their own search box. */
    private fun navigate(to: String, mode: String): String? {
        if (to.isBlank()) return "empty"
        val m = when (mode) {
            "walking" -> "w"
            "bicycling" -> "b"
            "two-wheeler" -> "l"
            else -> "d"
        }
        return openInMaps(Uri.parse("google.navigation:q=" + Uri.encode(to) + "&mode=" + m))
    }

    /* A place on the map, with its name on the pin. */
    private fun showPlace(latitude: Double, longitude: Double, name: String): String? {
        // The name ends at a bracket, so it can't have one itself.
        val label = name.replace(Regex("[()]"), " ")
        return openInMaps(Uri.parse("geo:0,0?q=" + Uri.encode("$latitude,$longitude($label)")))
    }

    /* Opens a link in Kevin Maps, or in Google Maps on a phone without it. */
    private fun openInMaps(link: Uri): String? {
        for (mapApp in listOf(KEVIN_MAPS, GOOGLE_MAPS)) {
            val intent = Intent(Intent.ACTION_VIEW, link)
                .setPackage(mapApp)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                startActivity(intent)
                return null
            } catch (e: ActivityNotFoundException) {
                // Not on this phone, or too old to know the link.
                continue
            }
        }
        return "missing"
    }

    /* The phone app with a number in it. The person starts the call. */
    private fun call(number: String): String? {
        if (!Regex("^\\+?[0-9]{3,20}$").matches(number)) return "bad"
        return try {
            startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            null
        } catch (e: ActivityNotFoundException) {
            "missing"
        }
    }

    private var phoneBookWait: MethodChannel.Result? = null

    /* The numbers in the contacts. Android asks the person the first time, and
     * the answer to that comes in onRequestPermissionsResult. */
    private fun phoneBook(result: MethodChannel.Result) {
        if (!contacts.hasPhone()) {
            result.success(null)
            return
        }
        if (contacts.isAllowed()) {
            sendPhoneBook(result)
            return
        }
        phoneBookWait?.success(null)
        phoneBookWait = result
        requestPermissions(PhoneContacts.PERMISSIONS, ASK_CONTACTS)
    }

    private fun answerPhoneBook() {
        val result = phoneBookWait ?: return
        phoneBookWait = null
        if (contacts.isAllowed()) {
            sendPhoneBook(result)
        } else {
            result.success(mapOf("error" to "refused"))
        }
    }

    private fun sendPhoneBook(result: MethodChannel.Result) {
        thread {
            val book = try {
                contacts.read()
            } catch (e: RuntimeException) {
                Log.w("Kevin", "The contacts could not be read: ${e.javaClass.simpleName}")
                null
            }
            runOnUiThread { result.success(book) }
        }
    }

    private val phonePosition by lazy { PhonePosition(this) }
    private var positionWait: MethodChannel.Result? = null

    /* Where the phone is. Android asks the person only when [mayAsk], and the
     * answer to that comes in onRequestPermissionsResult. */
    private fun position(mayAsk: Boolean, result: MethodChannel.Result) {
        if (phonePosition.isAllowed()) {
            phonePosition.find { result.success(it) }
            return
        }
        if (!mayAsk) {
            result.success(mapOf("error" to "not_asked"))
            return
        }
        positionWait?.success(mapOf("error" to "unknown"))
        positionWait = result
        requestPermissions(PhonePosition.PERMISSIONS, ASK_POSITION)
    }

    private fun answerPosition() {
        val result = positionWait ?: return
        positionWait = null
        if (phonePosition.isAllowed()) {
            phonePosition.find { result.success(it) }
        } else {
            result.success(mapOf("error" to "refused"))
        }
    }

    /* A report of one of Kevin's answers (report.dart): a new GitHub issue
     * in the browser. Only that issue page may open from here, checked again
     * after Dart, so no other link can open. */
    private fun report(address: String): String? {
        if (!address.startsWith("https://github.com/kevin-the-llm/kevin-app/issues/new?")) return "bad"
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(address))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            null
        } catch (e: ActivityNotFoundException) {
            "missing"
        }
    }

    /* A link in an answer, after the person said yes to its address
     * (lib/link.dart), or what Kevin read (lib/found_in.dart). That opens in
     * its own app. Checked here again: besides those, only web pages open. */
    private fun web(address: String): String? {
        val uri = Uri.parse(address)
        if (openInKevinApp(uri)) return null
        if (uri.scheme != "https" && uri.scheme != "http") return "bad"
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, uri)
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            null
        } catch (e: ActivityNotFoundException) {
            "missing"
        }
    }

    /* False when it is not for a Kevin app, or that app is not on the phone. */
    private fun openInKevinApp(uri: Uri): Boolean {
        val intent = KevinItems.intentFor(uri) ?: return false
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    /* An app's page in a store. "play" opens the Play Store app (or the Play
     * web page when the Play Store app is missing). "fdroid" opens the
     * owner's F-Droid store: the first F-Droid client in FDROID_CLIENTS that is on
     * the phone. Other stores (Aurora, Amazon) also open market:// links, so
     * no app outside that list is used. The id was
     * checked in Dart; it is checked here again, so no other link can open. */
    private fun store(store: String, id: String): String? {
        if (!Regex("^[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+$").matches(id)) return "bad"
        val market = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + id))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (store == "fdroid") {
            val handlers = packageManager.queryIntentActivities(market, 0)
                .map { it.activityInfo.packageName }.toSet()
            val client = FDROID_CLIENTS.firstOrNull { it in handlers } ?: return "missing"
            return try {
                startActivity(market.setPackage(client))
                null
            } catch (e: ActivityNotFoundException) {
                "missing"
            }
        }
        if (store != "play") return "bad"
        return try {
            startActivity(Intent(market).setPackage(PLAY_STORE))
            null
        } catch (e: ActivityNotFoundException) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW,
                    Uri.parse("https://play.google.com/store/apps/details?id=" + id))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                null
            } catch (e: ActivityNotFoundException) {
                "missing"
            }
        }
    }

    /* YouTube Music finds and loads the song from a search, but it does not
     * always start it. So the app presses "play" (not "play/pause", which
     * would stop a song that did start) until music sounds, for 12 seconds
     * at most. The press goes to YouTube Music only: a general media press
     * goes to the app that played sound last, which can be another app. */
    private fun pressPlayWhenLoaded() {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val main = Handler(Looper.getMainLooper())
        var tries = 0
        val check = object : Runnable {
            override fun run() {
                if (audio.isMusicActive || tries >= 8) return
                tries++
                pressIn(YOUTUBE_MUSIC, KeyEvent.KEYCODE_MEDIA_PLAY)
                main.postDelayed(this, 1500)
            }
        }
        main.postDelayed(check, 2500)
    }

    /* A media button press for one app only, as its own media button
     * receiver gets it from headphones. */
    private fun pressIn(app: String, code: Int) {
        for (way in intArrayOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            sendBroadcast(Intent(Intent.ACTION_MEDIA_BUTTON)
                .setPackage(app)
                .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(way, code)))
        }
    }

    private fun press(audio: AudioManager, code: Int) {
        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
    }

    /* A media button press, as from headphones: it goes to the app that
     * plays music now. Volume goes up or down two steps. */
    private fun key(action: String): String? {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        when (action) {
            "volume_up", "volume_down" -> {
                val way = if (action == "volume_up") AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER
                repeat(2) { audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, way, AudioManager.FLAG_SHOW_UI) }
            }
            else -> {
                val code = when (action) {
                    "pause" -> KeyEvent.KEYCODE_MEDIA_PAUSE
                    // "Play again" means Kevin's music, so only YouTube Music.
                    "resume" -> { pressIn(YOUTUBE_MUSIC, KeyEvent.KEYCODE_MEDIA_PLAY); return null }
                    "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
                    "previous" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
                    else -> return "unknown"
                }
                press(audio, code)
            }
        }
        return null
    }

    // --- a photo for Kevin ---------------------------------------------------

    private var photoWait: MethodChannel.Result? = null

    /* Opens the camera, or the phone's photo picker. The answer comes in
     * onActivityResult. The picker needs no permission: it gives only the
     * photos the person picks. The picker lets the person pick up to
     * [MAX_PICK] photos at once. */
    private fun photo(from: String, result: MethodChannel.Result) {
        photoWait?.success(null)
        photoWait = result
        if (from != "camera") {
            openPicker()
            return
        }
        // The manifest lists the camera permission for the live camera, so
        // Android refuses the camera app to Kevin until the person allows it.
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), ASK_CAMERA)
            return
        }
        openCamera()
    }

    // --- files for Kevin -----------------------------------------------------

    protected val phoneFiles by lazy { PhoneFiles(this) { shrink(it) } }
    private var filesWait: MethodChannel.Result? = null

    /* Opens the phone's file picker. The answer comes in onActivityResult. The
     * picker needs no permission: it gives only the files the person picks. */
    private fun pickFiles(result: MethodChannel.Result) {
        filesWait?.success(null)
        filesWait = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        try {
            startActivityForResult(intent, PICK_FILES)
        } catch (e: ActivityNotFoundException) {
            filesWait = null
            result.success(mapOf("error" to "missing"))
        }
    }

    private fun answerFiles(uris: List<Uri>) {
        val result = filesWait ?: return
        filesWait = null
        if (uris.isEmpty()) {
            result.success(null)
            return
        }
        thread {
            val files = phoneFiles.readAll(uris)
            runOnUiThread { result.success(mapOf("files" to files)) }
        }
    }

    private fun pdfPages(pdf: ByteArray, most: Int, result: MethodChannel.Result) {
        thread {
            val pages = try {
                phoneFiles.pdfPages(pdf, most)
            } catch (e: Exception) {
                // A broken PDF, or one with a password.
                mapOf("error" to "unreadable")
            }
            runOnUiThread { result.success(pages) }
        }
    }

    /* The camera app, which writes its photo into PhotoProvider's one file. */
    private fun openCamera() {
        File(cacheDir, PhotoProvider.FILE).delete()
        val uri = PhotoProvider.uri(this)
        val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
            .putExtra(MediaStore.EXTRA_OUTPUT, uri)
            .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            .also { it.clipData = ClipData.newRawUri("", uri) }
        startForPhoto(intent, TAKE_PHOTO)
    }

    /* The phone's photo picker, or the older "get content" on Android 12 and below. */
    private fun openPicker() {
        val intent = if (Build.VERSION.SDK_INT >= 33) {
            val most = minOf(MAX_PICK, MediaStore.getPickImagesMaxLimit())
            Intent(MediaStore.ACTION_PICK_IMAGES).also {
                if (most > 1) it.putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, most)
            }
        } else {
            Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE)
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        startForPhoto(intent, PICK_PHOTO)
    }

    /* Starts the camera or the picker. If it cannot start, the waiting call
     * gets the reason instead of the app closing. */
    private fun startForPhoto(intent: Intent, requestCode: Int) {
        try {
            startActivityForResult(intent, requestCode)
        } catch (e: ActivityNotFoundException) {
            answerPhoto(mapOf("error" to "missing"))
        } catch (e: SecurityException) {
            answerPhoto(mapOf("error" to "refused"))
        }
    }

    /* Gives [answer] to the call that waits for a photo, if one still waits. */
    private fun answerPhoto(answer: Map<String, Any>?) {
        val result = photoWait ?: return
        photoWait = null
        result.success(answer)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == ASK_POSITION) answerPosition()
        if (requestCode == ASK_CONTACTS) answerPhoneBook()
        if (requestCode != ASK_CAMERA || photoWait == null) return
        val allowed = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (allowed) {
            openCamera()
        } else {
            answerPhoto(mapOf("error" to "refused"))
        }
    }

    @Deprecated("FlutterActivity still delivers results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_FILES) {
            answerFiles(if (resultCode == Activity.RESULT_OK) picked(data) else emptyList())
            return
        }
        if (requestCode != TAKE_PHOTO && requestCode != PICK_PHOTO) return
        val result = photoWait ?: return
        photoWait = null
        val taken = File(cacheDir, PhotoProvider.FILE)
        if (requestCode == PICK_PHOTO) {
            val uris = picked(data)
            if (resultCode != Activity.RESULT_OK || uris.isEmpty()) {
                result.success(null)
                return
            }
            // Several photos: {"photos": [photo, ...]}. A photo that cannot
            // be read is left out; with none left it is "unreadable".
            Thread {
                val photos = uris.mapNotNull { uri ->
                    try { shrink(uri) } catch (e: Exception) { null }
                }
                val out = if (photos.isEmpty()) mapOf("error" to "unreadable")
                          else mapOf("photos" to photos)
                runOnUiThread { result.success(out) }
            }.start()
            return
        }
        val uri = Uri.fromFile(taken)
        if (resultCode != Activity.RESULT_OK) {
            taken.delete()
            result.success(null)
            return
        }
        Thread {
            val out = try { shrink(uri) } catch (e: Exception) { mapOf("error" to "unreadable") }
            taken.delete()
            runOnUiThread { result.success(out) }
        }.start()
    }

    /* The photos or files the picker gave back, in the order picked: several come in
     * clipData, one may come only in data. At most [MAX_PICK]. */
    private fun picked(data: Intent?): List<Uri> {
        if (data == null) return emptyList()
        val clip = data.clipData
        val uris = if (clip != null && clip.itemCount > 0) {
            (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
        } else {
            listOfNotNull(data.data)
        }
        return uris.distinct().take(MAX_PICK)
    }

    /* A frame of the live camera (live_eye.dart): the JPEG that the camera
     * wrote into the app's cache, made small and new like a photo. The file
     * is deleted after. Only a file in the app's own cache is read. */
    private fun frame(path: String, result: MethodChannel.Result) {
        val file = File(path)
        val inCache = try {
            file.canonicalPath.startsWith(cacheDir.canonicalPath + File.separator)
        } catch (e: Exception) { false }
        if (!inCache) {
            result.success(mapOf("error" to "unreadable"))
            return
        }
        Thread {
            val out = try { shrink(Uri.fromFile(file), FRAME_SIDE) }
                      catch (e: Exception) { mapOf("error" to "unreadable") }
            file.delete()
            runOnUiThread { result.success(out) }
        }.start()
    }

    /* The photo as a JPEG of at most [maxSide] pixels on its long side, turned
     * the right way up. A new JPEG has no EXIF data, so the place where the
     * photo was taken does not go to the server. */
    private fun shrink(uri: Uri, maxSide: Int = MAX_SIDE): Map<String, Any> {
        val bitmap: Bitmap = if (Build.VERSION.SDK_INT >= 28) {
            val source = if (uri.scheme == "file") ImageDecoder.createSource(File(uri.path!!))
                         else ImageDecoder.createSource(contentResolver, uri)
            // ImageDecoder turns the photo by its EXIF orientation itself.
            ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val w = info.size.width
                val h = info.size.height
                val scale = minOf(1.0, maxSide.toDouble() / maxOf(w, h))
                if (scale < 1.0) decoder.setTargetSize(maxOf(1, (w * scale).toInt()), maxOf(1, (h * scale).toInt()))
            }
        } else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
            val raw = contentResolver.openInputStream(uri)!!.use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            }!!
            val turn = contentResolver.openInputStream(uri)!!.use {
                when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                    else -> 0f
                }
            }
            val scale = minOf(1f, maxSide.toFloat() / maxOf(raw.width, raw.height))
            val m = Matrix().apply { postScale(scale, scale); postRotate(turn) }
            Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
        }
        return asPhoto(bitmap)
    }

    /* [picture] with at most [maxSide] pixels on its long side. */
    protected fun shrink(picture: Bitmap, maxSide: Int): Bitmap {
        val longSide = maxOf(picture.width, picture.height)
        if (longSide <= maxSide) return picture
        val scale = maxSide.toFloat() / longSide
        val smaller = Matrix().apply { postScale(scale, scale) }
        return Bitmap.createBitmap(picture, 0, 0, picture.width, picture.height, smaller, true)
    }

    /* [bitmap] as a JPEG, in the form that lib/photo.dart reads. */
    protected fun asPhoto(bitmap: Bitmap): Map<String, Any> {
        val bytes = ByteArrayOutputStream().use {
            bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it)
            it.toByteArray()
        }
        return mapOf("bytes" to bytes, "width" to bitmap.width, "height" to bitmap.height)
    }

    companion object {
        const val TAKE_PHOTO = 4101
        const val PICK_PHOTO = 4102
        const val ASK_CAMERA = 4103
        const val ASK_POSITION = 4104
        const val PICK_FILES = 4105
        const val ASK_CONTACTS = 4106
        const val MAX_SIDE = 2048
        const val MAX_PICK = 10
        // A live camera frame is smaller: it goes with every sentence.
        const val FRAME_SIDE = 768
        const val YOUTUBE_MUSIC = "com.google.android.apps.youtube.music"
        const val KEVIN_MAPS = "io.github.kevin_the_llm.kevinmaps"
        /* SyncProvider.kt in the kevin-tasks repo answers there. */
        const val KEVIN_TASKS_SYNC = "io.github.kevin_the_llm.kevintasks.sync"
        const val GOOGLE_MAPS = "com.google.android.apps.maps"
        const val PLAY_STORE = "com.android.vending"
        /* F-Droid clients that can hold the owner's store, in order. */
        val FDROID_CLIENTS = listOf("org.fdroid.fdroid", "org.fdroid.basic", "com.looker.droidify")
    }
}
