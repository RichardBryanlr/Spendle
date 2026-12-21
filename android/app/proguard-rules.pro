# Leitor de texto da etiqueta (google_mlkit_text_recognition): o plugin cita
# os leitores de chinês, devanágari, japonês e coreano, mas o app só usa o
# latino e não inclui os outros. Sem estas linhas o R8 para o APK de
# publicação por "classe faltando".
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
