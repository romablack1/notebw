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


/*
 * Some Flutter plugins declare an older compileSdk in their own Android
 * library module. Keep every Android subproject aligned with the app API
 * level so AAR metadata checks do not fail (for example file_picker).
 */
subprojects {
    afterEvaluate {
        val androidExtension = extensions.findByName("android")
        if (androidExtension != null) {
            val compileSdkSetter = androidExtension.javaClass.methods.firstOrNull {
                it.name == "setCompileSdk" && it.parameterCount == 1
            } ?: error("Cannot configure compileSdk for Android module ${project.path}")

            compileSdkSetter.invoke(androidExtension, 36)
            logger.lifecycle("[NoteBW] ${project.path}: compileSdk set to API 36")
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
