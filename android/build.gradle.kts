allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// camera_android_camerax's own compile classpath is missing androidx.concurrent:concurrent-futures,
// which its camera-core AAR needs to resolve a type-use @NonNull annotation on
// CallbackToFutureAdapter -- fails compileDebugJavaWithJavac with "class file ... not found".
// Adding the dependency to the app module alone doesn't help since it's a separate subproject;
// inject it into every Android subproject that has an `implementation` configuration instead.
subprojects {
    pluginManager.withPlugin("com.android.library") {
        dependencies.add("implementation", "androidx.concurrent:concurrent-futures:1.2.0")
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
