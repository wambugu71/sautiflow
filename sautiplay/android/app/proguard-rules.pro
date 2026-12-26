# NewPipeExtractor + Mozilla Rhino rules
-keep class org.mozilla.javascript.** { *; }
-keep class org.mozilla.classfile.ClassFileWriter
-dontwarn org.mozilla.javascript.tools.**

# Desktop-only classes referenced by Rhino / JavaToJSONConverters not present in Android SDK
-dontwarn java.beans.BeanDescriptor
-dontwarn java.beans.BeanInfo
-dontwarn java.beans.IntrospectionException
-dontwarn java.beans.Introspector
-dontwarn java.beans.PropertyDescriptor
-dontwarn javax.script.**
-dontwarn jdk.dynalink.**
-dontwarn java.lang.management.**

# Timeago patterns resolved dynamically by NewPipeExtractor
-keep class org.schabi.newpipe.extractor.timeago.patterns.** { *; }
