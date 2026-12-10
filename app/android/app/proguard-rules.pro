# ML Kit (lector de texto y de códigos de las entradas, ver TicketOcr.kt).
#
# ML Kit descubre sus piezas por el manifiesto y las crea por reflexión, con el constructor
# sin argumentos de cada «ComponentRegistrar». R8 no ve esa llamada y quitaba el
# constructor: las piezas no se registraban y `TextRecognition.getClient()` caía con un
# NullPointerException (1.5.9 a 1.5.12). Con esto se quedan enteras.
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-keep class com.google.firebase.components.** { *; }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google.android.libraries.barhopper.** { *; }
