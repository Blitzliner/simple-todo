package com.example.minimaltodo.ui.components

import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.OutlinedTextField
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue

/**
 * Textfeld, dessen Text im ViewModel liegt (z. B. über einen StateFlow), das aber
 * Cursor und Markierung selbst hält.
 *
 * Reicht man einen reinen String durch einen asynchronen Flow zurück, hinkt der Wert
 * der Eingabe hinterher: Cursor springt, Markierungen gehen verloren. Hier bleibt die
 * [TextFieldValue]-Auswahl lokal erhalten; externe Änderungen (z. B. Spracheingabe)
 * werden nur übernommen, wenn sie nicht von der eigenen Eingabe stammen.
 */
@Composable
fun SyncedTextField(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    label: @Composable (() -> Unit)? = null,
    placeholder: @Composable (() -> Unit)? = null,
    trailingIcon: @Composable (() -> Unit)? = null,
    isError: Boolean = false,
    singleLine: Boolean = false,
    minLines: Int = 1,
    maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
) {
    var field by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    val emitted = remember { ArrayDeque<String>() }
    var lastExternal by remember { mutableStateOf(value) }

    if (value != lastExternal) {
        lastExternal = value
        if (value != field.text && value !in emitted) {
            emitted.clear()
            field = TextFieldValue(value, TextRange(value.length))
        }
    }

    OutlinedTextField(
        value = field,
        onValueChange = { new ->
            val textChanged = new.text != field.text
            field = new
            if (textChanged) {
                emitted.addLast(new.text)
                if (emitted.size > 8) emitted.removeFirst()
                onValueChange(new.text)
            }
        },
        modifier = modifier,
        label = label,
        placeholder = placeholder,
        trailingIcon = trailingIcon,
        isError = isError,
        singleLine = singleLine,
        minLines = minLines,
        maxLines = maxLines,
        keyboardOptions = keyboardOptions,
        keyboardActions = keyboardActions,
    )
}
