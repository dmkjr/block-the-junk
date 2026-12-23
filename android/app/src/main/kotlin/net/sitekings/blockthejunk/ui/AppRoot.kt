package net.sitekings.blockthejunk.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import net.sitekings.blockthejunk.R
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

private val background = Brush.linearGradient(listOf(Junk.ink, Color(0xFF061317), Junk.ink))

@Composable
fun AppRoot(model: AppViewModel, roleTick: Int, onRoleChanged: () -> Unit) {
    Box(Modifier.fillMaxSize().background(background)) {
        when {
            !model.loaded -> Unit
            !model.setupDone -> SetupWizard(model, roleTick, onRoleChanged)
            model.stack.isNotEmpty() -> ScreenHost(model.stack.last(), model, roleTick, onRoleChanged)
            else -> Tabs(model, roleTick, onRoleChanged)
        }
    }
}

@Composable
private fun Tabs(model: AppViewModel, roleTick: Int, onRoleChanged: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f)) {
            when (model.tab) {
                Tab.PROTECT -> ProtectScreen(model, roleTick, onRoleChanged)
                Tab.LOG -> LogScreen(model)
                Tab.YOU -> YouScreen(model)
            }
            // Content scrolls under the status bar, so give the clock and icons a solid backdrop.
            Box(Modifier.fillMaxWidth().windowInsetsTopHeight(WindowInsets.statusBars).background(Junk.ink).align(Alignment.TopStart))
        }
        NavigationBar(containerColor = Junk.surface, contentColor = Junk.text) {
            Tab.entries.forEach { tab ->
                val icon: ImageVector = when (tab) {
                    Tab.PROTECT -> Icons.Filled.Home
                    Tab.LOG -> Icons.AutoMirrored.Filled.List
                    Tab.YOU -> Icons.Filled.Person
                }
                NavigationBarItem(
                    selected = model.tab == tab, onClick = { model.tab = tab },
                    icon = { Icon(icon, contentDescription = null) }, label = { Text(tab.title) },
                    colors = NavigationBarItemDefaults.colors(
                        selectedIconColor = Junk.ink, selectedTextColor = Junk.mint, indicatorColor = Junk.mint,
                        unselectedIconColor = Junk.secondary, unselectedTextColor = Junk.secondary,
                    ),
                )
            }
        }
    }
}

@Composable
private fun ScreenHost(screen: Screen, model: AppViewModel, roleTick: Int, onRoleChanged: () -> Unit) {
    // Keyed so a new share into a screen that is already open starts with fresh state.
    key(screen) { ScreenContent(screen, model, roleTick, onRoleChanged) }
}

@Composable
private fun ScreenContent(screen: Screen, model: AppViewModel, roleTick: Int, onRoleChanged: () -> Unit) {
    when (screen) {
        is Screen.Report -> Page("Report junk", model) { ReportScreen(model, screen) }
        is Screen.PickNumber -> Page("Which number?", model) { PickNumberScreen(model, screen) }
        is Screen.Detail -> Page("Report receipt", model) { DetailScreen(model, screen.id, roleTick) }
        Screen.Calls -> Page("Screened calls", model) { CallsScreen(model) }
        Screen.PhoneCalls -> Page("Recent calls", model) { PhoneCallLogScreen(model) }
        is Screen.ScreenshotImport -> Page("Numbers from the image", model) { ScreenshotImportScreen(model, screen) }
        is Screen.TextCheck -> Page("Check a text", model) { TextCheckScreen(model, screen.prefill) }
        Screen.Profile -> Page("Complaint details", model) { ProfileScreen(model) }
        Screen.Destinations -> Page("Where reports go", model) { DestinationsScreen(model) }
        Screen.PrivateReportReview -> Page("Review private reports", model) { PrivateReportReviewScreen(model) }
        Screen.Privacy -> Page("Privacy", model) { PrivacyScreen(model) }
        Screen.Backup -> Page("Export and back up", model) { BackupScreen(model) }
        Screen.About -> Page("Why we built this", model) { AboutScreen(model) }
        Screen.Setup -> SetupWizard(model, roleTick, onRoleChanged)
    }
}

/** A pushed screen: back button, title, and a scrolling column of cards. */
@Composable
fun Page(title: String, model: AppViewModel, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton({ model.pop() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.cd_back), tint = Junk.text) }
            Text(title, Modifier.heading(), style = MaterialTheme.typography.titleLarge)
        }
        Body(content)
    }
}

/** The scrolling column every screen uses: 18 dp gutters, readable width on tablets. */
@Composable
fun Body(content: @Composable () -> Unit) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 720.dp).fillMaxWidth().verticalScroll(rememberScrollState())
                .windowInsetsPadding(WindowInsets.systemBars.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal))
                .padding(horizontal = 18.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            content()
        }
    }
}

/** A tab's title block. */
@Composable
fun TabHeader(eyebrow: String, title: String) {
    Column(Modifier.statusBarsPadding().padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Eyebrow(eyebrow)
        Text(title, Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
    }
}

private val dateFormat: DateTimeFormatter = DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)

fun formatTime(at: Instant): String = dateFormat.withZone(ZoneId.systemDefault()).format(at)
