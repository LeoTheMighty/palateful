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

// andbld1 layer 5: one JVM target for every Kotlin plugin module.
// A plugin that pins nothing (receive_sharing_intent 1.8.1) gets AGP's Java
// default, 1.8, and KGP's Kotlin default, which is whatever JDK runs Gradle
// (21 locally, 17 on CI). Kotlin 2.x fails the build on that mismatch, and
// even where it passed the bytecode would depend on the machine. 17 because
// raising a target never breaks a compile but lowering one can (a plugin whose
// Java source needs 17 would not build at 11), and 17 is the minimum JDK
// AGP 8 runs on, so it is always available. (deps1: the app module is on 17
// too now, via AGP 9 built-in Kotlin; this block still covers the plugins
// that apply KGP themselves — home_widget 0.11 pins jvmTarget 1.8.)
// Must stay above evaluationDependsOn(":app"): afterEvaluate throws on a
// project that is already evaluated, and it has to run before AGP's own
// afterEvaluate locks compileOptions.
val pluginJvmTarget = JavaVersion.VERSION_17
subprojects {
    if (path == ":app") return@subprojects
    afterEvaluate {
        if (!pluginManager.hasPlugin("org.jetbrains.kotlin.android")) return@afterEvaluate
        extensions.getByType<com.android.build.gradle.BaseExtension>().compileOptions {
            sourceCompatibility = pluginJvmTarget
            targetCompatibility = pluginJvmTarget
        }
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinJvmCompile>().configureEach {
            compilerOptions.jvmTarget.set(
                org.jetbrains.kotlin.gradle.dsl.JvmTarget.fromTarget(pluginJvmTarget.toString()),
            )
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
