# JNA (usado pelo Vosk) - não remover nem renomear
-keep class com.sun.jna.* { *; }
-keepclassmembers class * extends com.sun.jna.* { public *; }
# JNA referencia AWT, que não existe no Android
-dontwarn java.awt.**
