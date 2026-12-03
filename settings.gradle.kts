pluginManagement {
    repositories {
        google()
        // Mirror di Maven Central (Google): Maven Central limita le richieste dai runner
        // della CI ("429 Too Many Requests"). Se manca qualcosa, Gradle prova i successivi.
        maven("https://maven-central.storage-download.googleapis.com/maven2/") { name = "MavenCentralMirror" }
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        // Mirror di Maven Central (Google): Maven Central limita le richieste dai runner
        // della CI ("429 Too Many Requests"). Se manca qualcosa, Gradle prova i successivi.
        maven("https://maven-central.storage-download.googleapis.com/maven2/") { name = "MavenCentralMirror" }
        mavenCentral()
    }
}
rootProject.name = "myFifty"
include(":app")
