# LiteRT-LM's native code calls these classes by name, and the library brings no
# rule for it. Without this the release build cannot answer offline.
-keep class com.google.ai.edge.litertlm.** { *; }
