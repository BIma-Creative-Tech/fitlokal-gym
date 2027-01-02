package tech.bimacreative.gym_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import java.time.LocalDateTime
import java.time.Period
import java.time.ZoneId
import kotlin.reflect.KClass
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Membaca langkah, detak jantung, berat badan, dan latihan dari Health Connect lewat channel "gym/kesehatan".
 * Aplikasi hanya meminta izin baca. Data yang ditulis aplikasi ini sendiri tidak ikut dibaca.
 */
class Kesehatan(private val activity: Activity) {
    private val scope: CoroutineScope = MainScope()
    private var waiting: MethodChannel.Result? = null
    private val contract = PermissionController.createRequestPermissionResultContract()

    /** Aplikasi dibuka dari Health Connect untuk menampilkan pemberitahuan privasi. */
    var privacy = false

    private val permissions: Map<String, Set<String>> = mapOf(
        "langkah" to setOf(HealthPermission.getReadPermission(StepsRecord::class)),
        "jantung" to setOf(HealthPermission.getReadPermission(HeartRateRecord::class), HealthPermission.getReadPermission(RestingHeartRateRecord::class)),
        "berat" to setOf(HealthPermission.getReadPermission(WeightRecord::class)),
        "latihan" to setOf(HealthPermission.getReadPermission(ExerciseSessionRecord::class)),
    )

    private fun client() = HealthConnectClient.getOrCreate(activity)

    /** Jenis data yang izinnya lengkap. Untuk detak jantung, cukup salah satu izinnya. */
    private fun kindsOf(granted: Set<String>) = permissions.filter { (k, p) -> if (k == "jantung") p.any { it in granted } else granted.containsAll(p) }.keys.toList()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(
                when (HealthConnectClient.getSdkStatus(activity)) {
                    HealthConnectClient.SDK_AVAILABLE -> "ada"
                    HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "perbarui"
                    else -> "tidak"
                },
            )
            "privasi" -> { result.success(privacy); privacy = false }
            "izin" -> scope.launch { run(result) { kindsOf(client().permissionController.getGrantedPermissions()) } }
            "minta" -> {
                if (waiting != null) return result.error("sibuk", "Layar izin sedang terbuka.", null)
                waiting = result
                try {
                    activity.startActivityForResult(contract.createIntent(activity, permissions.values.flatten().toSet()), REQUEST)
                } catch (e: Exception) {
                    waiting = null
                    result.error("izin", e.message, null)
                }
            }
            "pasang" -> {
                val store = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$PROVIDER&url=healthconnect%3A%2F%2Fonboarding"))
                    .setPackage("com.android.vending").putExtra("overlay", true).putExtra("callerId", activity.packageName)
                try {
                    activity.startActivity(store)
                } catch (e: ActivityNotFoundException) {
                    activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$PROVIDER")))
                }
                result.success(null)
            }
            "cabut" -> scope.launch { run(result) { client().permissionController.revokeAllPermissions(); null } }
            "baca" -> scope.launch {
                run(result) { read(Instant.ofEpochMilli(call.argument<Number>("dari")!!.toLong()), Instant.ofEpochMilli(call.argument<Number>("sampai")!!.toLong())) }
            }
            else -> result.notImplemented()
        }
    }

    /** Hasil layar izin. Benar bila permintaan ini milik Health Connect. */
    fun onResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val r = waiting ?: return true
        waiting = null
        r.success(kindsOf(contract.parseResult(resultCode, data)))
        return true
    }

    fun close() = scope.cancel()

    private suspend fun run(result: MethodChannel.Result, work: suspend () -> Any?) {
        try {
            result.success(work())
        } catch (e: Exception) {
            result.error("kesehatan", e.message, null)
        }
    }

    private suspend fun read(from: Instant, to: Instant): Map<String, Any> {
        val c = client()
        val ok = kindsOf(c.permissionController.getGrantedPermissions())
        val zone = ZoneId.systemDefault()
        val byDay = TimeRangeFilter.between(LocalDateTime.ofInstant(from, zone), LocalDateTime.ofInstant(to, zone))
        val range = TimeRangeFilter.between(from, to)
        val mine = activity.packageName
        val out = mutableMapOf<String, Any>()
        if ("langkah" in ok) {
            out["steps"] = c.aggregateGroupByPeriod(AggregateGroupByPeriodRequest(setOf(StepsRecord.COUNT_TOTAL), byDay, Period.ofDays(1)))
                .mapNotNull { g -> g.result[StepsRecord.COUNT_TOTAL]?.let { g.startTime.toLocalDate().toString() to it } }.toMap()
        }
        if ("jantung" in ok) {
            val granted = c.permissionController.getGrantedPermissions()
            if (HealthPermission.getReadPermission(HeartRateRecord::class) in granted) {
                out["average"] = c.aggregateGroupByPeriod(AggregateGroupByPeriodRequest(setOf(HeartRateRecord.BPM_AVG), byDay, Period.ofDays(1)))
                    .mapNotNull { g -> g.result[HeartRateRecord.BPM_AVG]?.let { g.startTime.toLocalDate().toString() to it } }.toMap()
            }
            if (HealthPermission.getReadPermission(RestingHeartRateRecord::class) in granted) {
                // Nilai terendah per hari, bila jam tangan mencatat lebih dari sekali.
                val rest = mutableMapOf<String, Long>()
                for (r in all(c, RestingHeartRateRecord::class, range)) {
                    val day = r.time.atZone(r.zoneOffset ?: zone).toLocalDate().toString()
                    rest[day] = minOf(rest[day] ?: Long.MAX_VALUE, r.beatsPerMinute)
                }
                out["resting"] = rest
            }
        }
        if ("berat" in ok) {
            out["weights"] = all(c, WeightRecord::class, range).filter { it.metadata.dataOrigin.packageName != mine }.map {
                mapOf("id" to it.metadata.id, "at" to it.time.toString(), "kg" to it.weight.inKilograms, "app" to it.metadata.dataOrigin.packageName)
            }
        }
        if ("latihan" in ok) {
            out["sessions"] = all(c, ExerciseSessionRecord::class, range).filter { it.metadata.dataOrigin.packageName != mine }.map {
                mapOf(
                    "id" to it.metadata.id, "kind" to kindName(it.exerciseType), "title" to it.title,
                    "start" to it.startTime.toString(), "end" to it.endTime.toString(), "app" to it.metadata.dataOrigin.packageName,
                )
            }
        }
        return out
    }

    private suspend fun <T : Record> all(c: HealthConnectClient, type: KClass<T>, range: TimeRangeFilter): List<T> {
        val l = mutableListOf<T>()
        var token: String? = null
        do {
            val r = c.readRecords(ReadRecordsRequest(type, range, pageToken = token))
            l += r.records
            token = r.pageToken
        } while (token != null && l.size < 5000)
        return l
    }

    private fun kindName(t: Int) = when (t) {
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING, ExerciseSessionRecord.EXERCISE_TYPE_RUNNING_TREADMILL -> "lari"
        ExerciseSessionRecord.EXERCISE_TYPE_WALKING -> "jalan"
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING -> "sepeda"
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING_STATIONARY -> "sepeda_statis"
        ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_POOL, ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_OPEN_WATER -> "renang"
        ExerciseSessionRecord.EXERCISE_TYPE_HIKING -> "mendaki"
        ExerciseSessionRecord.EXERCISE_TYPE_YOGA -> "yoga"
        ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING, ExerciseSessionRecord.EXERCISE_TYPE_WEIGHTLIFTING -> "beban"
        ExerciseSessionRecord.EXERCISE_TYPE_HIGH_INTENSITY_INTERVAL_TRAINING -> "hiit"
        ExerciseSessionRecord.EXERCISE_TYPE_ELLIPTICAL -> "elliptical"
        ExerciseSessionRecord.EXERCISE_TYPE_ROWING_MACHINE -> "dayung"
        ExerciseSessionRecord.EXERCISE_TYPE_PILATES -> "pilates"
        ExerciseSessionRecord.EXERCISE_TYPE_BADMINTON -> "bulu_tangkis"
        ExerciseSessionRecord.EXERCISE_TYPE_SOCCER -> "sepak_bola"
        ExerciseSessionRecord.EXERCISE_TYPE_BASKETBALL -> "basket"
        ExerciseSessionRecord.EXERCISE_TYPE_TENNIS -> "tenis"
        else -> "lain"
    }

    companion object {
        const val REQUEST = 4107
        const val PROVIDER = "com.google.android.apps.healthdata"
        const val RATIONALE = "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"
    }
}
