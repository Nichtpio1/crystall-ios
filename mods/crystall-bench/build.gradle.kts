// Crystall Benchmark: flies through a world and measures how fast each setting and shader pack is.
plugins {
    id("java")
    id("fabric-loom") version "1.14.10"
}

version = "0.1.0"
group = "net.crystall"

// 1.21.10: gradle -Pmc=1.21.10 -Psources=<the folder older.py made>
val mc = providers.gradleProperty("mc").getOrElse("1.21.11")
val mappingsBuild = mapOf("1.21.11" to "4", "1.21.10" to "3", "1.21.8" to "1").getValue(mc)
val sources = file(providers.gradleProperty("sources").getOrElse("."))
sourceSets.main {
    java.setSrcDirs(listOf(sources.resolve("src/main/java")))
    resources.setSrcDirs(listOf(sources.resolve("src/main/resources")))
}

loom {
    runs.named("client") {
        property("crystall.benchmark", providers.gradleProperty("plan").getOrElse(""))
        programArgs("--width", "1024", "--height", "600")
        runDir(providers.gradleProperty("runDir").getOrElse("run"))
    }
}

repositories {
    maven("https://maven.fabricmc.net/")
    mavenCentral()
}

dependencies {
    minecraft("com.mojang:minecraft:$mc")
    mappings("net.fabricmc:yarn:$mc+build.$mappingsBuild:v2")
    modImplementation("net.fabricmc:fabric-loader:0.20.1")
}

java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}

tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.release.set(21)
}

tasks.withType<org.gradle.api.tasks.bundling.Jar>().configureEach {
    archiveBaseName.set(if (mc == "1.21.11") "crystall-bench" else "crystall-bench-$mc")
}
