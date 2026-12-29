# Klipo release shrinking rules. Flutter, Pigeon and Media3 ship their own
# consumer rules; keep only what is reached by name from outside Kotlin code.

# Pigeon errors and messages cross the platform channel through generated
# codecs (no reflection), so nothing extra is needed for them.

# Classes referenced from the manifest are kept by AAPT; nothing else is
# instantiated by name.
