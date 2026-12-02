package com.uce.app

import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.uce.app.ui.analysis.AnalysisScreen
import com.uce.app.ui.editor.EditorScreen
import com.uce.app.ui.formats.FormatsScreen
import com.uce.app.ui.home.HomeScreen
import com.uce.app.ui.projects.ProjectDetailScreen
import com.uce.app.ui.projects.ProjectsScreen
import com.uce.app.ui.samples.SamplesScreen
import com.uce.app.ui.settings.SettingsScreen
import com.uce.app.ui.theme.UceTheme

/** AppCompatActivity so that per-app language selection (Arabic / English) works on all API levels. */
class MainActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val settings = container.settings
        setContent {
            val theme by settings.theme.collectAsStateWithLifecycle()
            UceTheme(theme) {
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    AppNavigation()
                }
            }
        }
    }
}

object Routes {
    const val HOME = "home"
    const val ANALYSIS = "analysis"
    const val PROJECTS = "projects"
    const val PROJECT = "project/{projectId}"
    const val EDITOR = "editor/{projectId}/{versionId}"
    const val FORMATS = "formats"
    const val SAMPLES = "samples"
    const val SETTINGS = "settings"

    fun project(id: Long) = "project/$id"
    fun editor(projectId: Long, versionId: Long) = "editor/$projectId/$versionId"
}

@Composable
private fun AppNavigation() {
    val nav = rememberNavController()
    val back: () -> Unit = { nav.popBackStack() }
    NavHost(navController = nav, startDestination = Routes.HOME) {
        composable(Routes.HOME) {
            HomeScreen(
                onImported = { nav.navigate(Routes.ANALYSIS) },
                onOpenProject = { nav.navigate(Routes.project(it)) },
                onProjects = { nav.navigate(Routes.PROJECTS) },
                onFormats = { nav.navigate(Routes.FORMATS) },
                onSamples = { nav.navigate(Routes.SAMPLES) },
                onSettings = { nav.navigate(Routes.SETTINGS) },
            )
        }
        composable(Routes.ANALYSIS) {
            AnalysisScreen(
                onBack = back,
                onProjectCreated = { id -> nav.navigate(Routes.project(id)) { popUpTo(Routes.HOME) } },
            )
        }
        composable(Routes.PROJECTS) {
            ProjectsScreen(onBack = back, onOpen = { nav.navigate(Routes.project(it)) })
        }
        composable(Routes.PROJECT, arguments = listOf(navArgument("projectId") { type = NavType.LongType })) { entry ->
            val id = entry.arguments?.getLong("projectId") ?: return@composable
            ProjectDetailScreen(
                projectId = id,
                onBack = back,
                onEdit = { versionId -> nav.navigate(Routes.editor(id, versionId)) },
                onDeleted = { nav.popBackStack() },
                onOpenProject = { other -> nav.navigate(Routes.project(other)) },
            )
        }
        composable(
            Routes.EDITOR,
            arguments = listOf(navArgument("projectId") { type = NavType.LongType }, navArgument("versionId") { type = NavType.LongType }),
        ) { entry ->
            val projectId = entry.arguments?.getLong("projectId") ?: return@composable
            val versionId = entry.arguments?.getLong("versionId") ?: return@composable
            EditorScreen(projectId = projectId, versionId = versionId, onBack = back)
        }
        composable(Routes.FORMATS) { FormatsScreen(onBack = back) }
        composable(Routes.SAMPLES) { SamplesScreen(onBack = back) }
        composable(Routes.SETTINGS) { SettingsScreen(onBack = back) }
    }
}
