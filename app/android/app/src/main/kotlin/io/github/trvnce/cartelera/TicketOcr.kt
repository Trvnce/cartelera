package io.github.trvnce.cartelera

import android.content.Context
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.io.File

/**
 * Lee el texto de una entrada en imagen (captura o foto) con ML Kit, en el propio móvil:
 * el modelo va dentro de la app y la imagen no sale del teléfono.
 */
object TicketOcr {
    /** [done] recibe el texto, o `null` si no se ha podido leer la imagen. */
    fun text(ctx: Context, path: String, done: (String?) -> Unit) {
        try {
            // fromFilePath respeta el giro que marque la foto (EXIF).
            val image = InputImage.fromFilePath(ctx, Uri.fromFile(File(path)))
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            recognizer.process(image)
                .addOnSuccessListener { done(it.text) }
                .addOnFailureListener { done(null) }
                .addOnCompleteListener { recognizer.close() }
        } catch (e: Exception) {
            done(null)
        }
    }
}
