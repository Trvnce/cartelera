package io.github.trvnce.cartelera

import android.content.Context
import android.net.Uri
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.io.File

/**
 * Lee una entrada en imagen (captura, foto o una página de PDF ya dibujada) con ML Kit, en
 * el propio móvil: los modelos van dentro de la app y la imagen no sale del teléfono.
 * Devuelve el texto, línea a línea con su sitio en la imagen, y los códigos (QR, PDF417,
 * Aztec, de barras…) con su contenido.
 */
object TicketOcr {
    /**
     * [done] recibe `{lines: [{t, x, y, w, h}], codes: [{v, f}]}`, o `null` y el motivo si la
     * imagen no se puede leer. Si falla solo una de las dos lecturas, llega la otra.
     */
    fun scan(ctx: Context, path: String, done: (Map<String, Any>?, String?) -> Unit) {
        try {
            // fromFilePath respeta el giro que marque la foto (EXIF).
            val image = InputImage.fromFilePath(ctx, Uri.fromFile(File(path)))
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            val scanner = BarcodeScanning.getClient()
            val text = recognizer.process(image)
            val codes = scanner.process(image)
            Tasks.whenAllComplete(text, codes).addOnCompleteListener {
                try {
                    val lines = ArrayList<Map<String, Any>>()
                    if (text.isSuccessful) {
                        for (block in text.result.textBlocks) {
                            for (line in block.lines) {
                                val box = line.boundingBox
                                lines.add(
                                    mapOf(
                                        "t" to line.text,
                                        "x" to (box?.left ?: 0),
                                        "y" to (box?.top ?: 0),
                                        "w" to (box?.width() ?: 0),
                                        "h" to (box?.height() ?: 0),
                                    )
                                )
                            }
                        }
                    }
                    val found = ArrayList<Map<String, Any>>()
                    if (codes.isSuccessful) {
                        // De arriba abajo, como en el papel: «entrada 1», «entrada 2»…
                        val sorted = codes.result.sortedWith(
                            compareBy({ it.boundingBox?.top ?: 0 }, { it.boundingBox?.left ?: 0 })
                        )
                        for (code in sorted) {
                            val value = code.rawValue ?: continue
                            if (value.isEmpty()) continue
                            found.add(mapOf("v" to value, "f" to format(code.format)))
                        }
                    }
                    if (!text.isSuccessful && !codes.isSuccessful) {
                        done(null, "texto: ${text.exception?.message}; código: ${codes.exception?.message}")
                    } else {
                        done(mapOf("lines" to lines, "codes" to found), null)
                    }
                } catch (e: Exception) {
                    done(null, e.toString())
                } finally {
                    recognizer.close()
                    scanner.close()
                }
            }
        } catch (e: Throwable) {
            done(null, e.toString())
        }
    }

    /** Nombre del tipo de código, el mismo que usa la parte de Dart para pintarlo. */
    private fun format(f: Int): String = when (f) {
        Barcode.FORMAT_QR_CODE -> "qr"
        Barcode.FORMAT_AZTEC -> "aztec"
        Barcode.FORMAT_PDF417 -> "pdf417"
        Barcode.FORMAT_DATA_MATRIX -> "datamatrix"
        Barcode.FORMAT_CODE_128 -> "code128"
        Barcode.FORMAT_CODE_39 -> "code39"
        Barcode.FORMAT_CODE_93 -> "code93"
        Barcode.FORMAT_EAN_13 -> "ean13"
        Barcode.FORMAT_EAN_8 -> "ean8"
        Barcode.FORMAT_ITF -> "itf"
        Barcode.FORMAT_UPC_A -> "upca"
        Barcode.FORMAT_UPC_E -> "upce"
        Barcode.FORMAT_CODABAR -> "codabar"
        else -> "otro"
    }
}
