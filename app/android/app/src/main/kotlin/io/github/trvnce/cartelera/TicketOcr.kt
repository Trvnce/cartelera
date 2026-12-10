package io.github.trvnce.cartelera

import android.content.Context
import android.net.Uri
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.barcode.BarcodeScanner
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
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
     * imagen no se puede leer. Si falla solo una de las dos lecturas, llega la otra (y, si la
     * que falla es el texto, el motivo en `problem`).
     */
    fun scan(ctx: Context, path: String, done: (Map<String, Any>?, String?) -> Unit) {
        try {
            // fromFilePath respeta el giro que marque la foto (EXIF). Cada lector va por su
            // lado, con su propia copia de la imagen: si uno no arranca, el otro lee igual.
            val uri = Uri.fromFile(File(path))
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            val text: Task<Text> = try {
                recognizer.process(InputImage.fromFilePath(ctx, uri))
            } catch (e: Throwable) {
                Tasks.forException(Exception(where(e)))
            }
            var scanner: BarcodeScanner? = null
            val codes: Task<List<Barcode>> = try {
                val client = BarcodeScanning.getClient()
                scanner = client
                client.process(InputImage.fromFilePath(ctx, uri))
            } catch (e: Throwable) {
                Tasks.forException(Exception(where(e)))
            }
            Tasks.whenAllComplete(text, codes).addOnCompleteListener {
                try {
                    // Un lector puede acabar «bien» y sin resultado (null): cuenta como vacío,
                    // y nunca tumba lo que haya leído el otro.
                    val lines = ArrayList<Map<String, Any>>()
                    val read: Text? = if (text.isSuccessful) text.result else null
                    for (block in read?.textBlocks ?: emptyList()) {
                        for (line in block.lines) {
                            val box = line.boundingBox
                            lines.add(
                                mapOf(
                                    "t" to (line.text ?: ""),
                                    "x" to (box?.left ?: 0),
                                    "y" to (box?.top ?: 0),
                                    "w" to (box?.width() ?: 0),
                                    "h" to (box?.height() ?: 0),
                                )
                            )
                        }
                    }
                    val found = ArrayList<Map<String, Any>>()
                    val seen: List<Barcode> = (if (codes.isSuccessful) codes.result else null) ?: emptyList()
                    // De arriba abajo, como en el papel: «entrada 1», «entrada 2»…
                    for (code in seen.sortedWith(compareBy({ it.boundingBox?.top ?: 0 }, { it.boundingBox?.left ?: 0 }))) {
                        val value = code.rawValue ?: continue
                        if (value.isEmpty()) continue
                        found.add(mapOf("v" to value, "f" to format(code.format)))
                    }
                    if (!text.isSuccessful && !codes.isSuccessful) {
                        done(null, "texto: ${text.exception?.message}; código: ${codes.exception?.message}")
                    } else {
                        // Si el texto falla pero hay códigos, la entrada se guarda igual y el
                        // motivo viaja aparte para que la pantalla lo cuente.
                        val out = HashMap<String, Any>()
                        out["lines"] = lines
                        out["codes"] = found
                        if (!text.isSuccessful) out["problem"] = text.exception?.message ?: "sin motivo"
                        done(out, null)
                    }
                } catch (e: Throwable) {
                    done(null, where(e))
                } finally {
                    recognizer.close()
                    scanner?.close()
                }
            }
        } catch (e: Throwable) {
            done(null, where(e))
        }
    }

    /** El fallo y dónde ha sido (las dos primeras líneas de su rastro), para diagnosticarlo. */
    private fun where(e: Throwable): String =
        e.toString() + e.stackTrace.take(2).joinToString("") { " @ ${it.className}.${it.methodName}:${it.lineNumber}" }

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
