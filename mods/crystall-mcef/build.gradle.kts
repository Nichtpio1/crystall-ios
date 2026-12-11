// Stand-in for the MCEF Modern mod on Crystall (iOS): Chromium cannot run on iOS, so the same API is
// served by iOS web views (Natives/web/CrystallWebView.m). The built jar is copied to
// Natives/resources/mods/ and put into Fabric 1.21.11 instances that use MCEF.
plugins {
    id("java")
    id("fabric-loom") version "1.14.10"
}

version = "999.0.0+crystall.1"
group = "net.crystall"

repositories {
    maven("https://maven.fabricmc.net/")
    mavenCentral()
}

// JCEF's Java API (BSD), taken from the MCEF Modern jar: mods talk to org.cef types, so it is merged into the jar
val shade: Configuration by configurations.creating
configurations.named("implementation") { extendsFrom(shade) }

dependencies {
    minecraft("com.mojang:minecraft:1.21.11")
    mappings("net.fabricmc:yarn:1.21.11+build.4:v2")
    modImplementation("net.fabricmc:fabric-loader:0.20.1")
    modImplementation("net.fabricmc.fabric-api:fabric-api:0.141.6+1.21.11")
    shade(files("libs/jcef-api.jar"))
}

java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}

tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.release.set(21)
}

tasks.processResources {
    inputs.property("version", project.version)
    filesMatching("fabric.mod.json") {
        expand(mapOf("version" to project.version))
    }
}

tasks.withType<org.gradle.api.tasks.bundling.Jar>().configureEach {
    archiveBaseName.set("mcef-modern-crystall-ios")
}

tasks.jar {
    duplicatesStrategy = DuplicatesStrategy.EXCLUDE
    from({ shade.map { zipTree(it) } }) {
        exclude("META-INF/MANIFEST.MF", "META-INF/*.SF", "META-INF/*.DSA", "META-INF/*.RSA", "module-info.class")
        rename("LICENSE.txt", "LICENSE_jcef")
    }
}
