package com.example.minimaltodo.data.backup

import android.net.Uri
import com.example.minimaltodo.data.preferences.SettingsRepository
import com.example.minimaltodo.data.repository.TodoRepository
import com.example.minimaltodo.util.DocumentIo
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/**
 * Hält eine JSON-Sicherung in einer vom Nutzer gewählten Datei aktuell.
 *
 * Die Datei wird über die System-Dateiauswahl (Storage Access Framework) gewählt. Liegt sie in einem
 * Ordner von Dropbox, OneDrive, Google Drive o. Ä., übernimmt deren App das Hochladen – die App selbst
 * braucht weder Internet-Berechtigung noch Konto. Geschrieben wird kurz nach der letzten Änderung.
 */
class AutoBackup(
    private val scope: CoroutineScope,
    private val repository: TodoRepository,
    private val settings: SettingsRepository,
    private val documents: DocumentIo,
    private val clock: () -> Long = System::currentTimeMillis,
) {

    @OptIn(FlowPreview::class, ExperimentalCoroutinesApi::class)
    fun start() {
        scope.launch {
            settings.settings.map { it.backupUri }.distinctUntilChanged().collectLatest { uri ->
                if (uri == null) return@collectLatest
                repository.allItems.debounce(DEBOUNCE_MS).collectLatest { backupNow(uri) }
            }
        }
    }

    /** Schreibt sofort. Gibt true zurück, wenn es geklappt hat. */
    suspend fun backupNow(uri: String? = null): Boolean {
        val target = uri ?: settings.settings.first().backupUri ?: return false
        return try {
            documents.writeText(Uri.parse(target), repository.exportJson())
            settings.setBackupResult(clock(), failed = false)
            true
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            settings.setBackupResult(clock(), failed = true)
            false
        }
    }

    private companion object {
        const val DEBOUNCE_MS = 3_000L
    }
}
