# Klipo release shrinking rules. Flutter, Pigeon and Media3 ship their own
# consumer rules; keep only what is reached by name from outside Kotlin code.

# Pigeon errors and messages cross the platform channel through generated
# codecs (no reflection), so nothing extra is needed for them.

# Classes referenced from the manifest are kept by AAPT; nothing else is
# instantiated by name.

# The tinyasr JNI library binds its functions by the Kotlin class and method
# names (Java_io_github_dotdeivid_tinyasr_TinyAsr_*): keep them as they are.
-keepclasseswithmembernames,includedescriptorclasses class io.github.dotdeivid.tinyasr.TinyAsr* {
    native <methods>;
}
