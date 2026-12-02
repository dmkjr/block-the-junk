package net.sitekings.blockthejunk.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import net.sitekings.blockthejunk.R

/** The same palette as the iPhone app (Brand: Ink, Signal Mint, Coral, Amber). */
object Junk {
    val ink = Color(0xFF090E13)
    val surface = Color(0xFF131A20)
    val raised = Color(0xFF1B2429)
    val mint = Color(0xFF54E6B8)
    val coral = Color(0xFFFF6E5C)
    val sky = Color(0xFF5EB8FF)
    val amber = Color(0xFFE3B341)
    val text = Color.White
    val secondary = Color(0xFFA3A9AD)
    val line = Color(0x1AFFFFFF)
}

private val scheme = darkColorScheme(
    primary = Junk.mint, onPrimary = Junk.ink, secondary = Junk.sky, onSecondary = Junk.ink,
    tertiary = Junk.amber, error = Junk.coral, onError = Junk.ink,
    background = Junk.ink, onBackground = Junk.text, surface = Junk.surface, onSurface = Junk.text,
    surfaceVariant = Junk.raised, onSurfaceVariant = Junk.secondary, outline = Junk.line, outlineVariant = Junk.line,
    surfaceContainer = Junk.surface, surfaceContainerHigh = Junk.raised, surfaceContainerHighest = Junk.raised,
    secondaryContainer = Junk.raised, onSecondaryContainer = Junk.mint,
)

private val type = Typography().run {
    copy(
        headlineSmall = headlineSmall.copy(fontWeight = FontWeight.Bold, fontSize = 24.sp, lineHeight = 30.sp),
        titleLarge = titleLarge.copy(fontWeight = FontWeight.Bold),
        titleMedium = titleMedium.copy(fontWeight = FontWeight.SemiBold),
        bodyMedium = bodyMedium.copy(fontSize = 15.sp, lineHeight = 21.sp),
    )
}

@Composable
fun JunkTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = scheme, typography = type) {
        // Screens draw their own gradient background, so text needs an explicit default color.
        CompositionLocalProvider(LocalContentColor provides Junk.text, content = content)
    }
}

@Composable
fun JunkCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Card(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(24.dp),
        colors = CardDefaults.cardColors(containerColor = Junk.surface),
        border = BorderStroke(1.dp, Junk.line),
    ) {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
    }
}

/** Marks a title as a heading so TalkBack users can jump between sections. */
fun Modifier.heading(): Modifier = semantics { heading() }

/** Reads a group of texts (a list row, a card of facts) as one TalkBack item. */
fun Modifier.mergedRow(label: String? = null): Modifier =
    if (label == null) semantics(mergeDescendants = true) {} else clearAndSetSemantics { contentDescription = label }

@Composable
fun Eyebrow(text: String, color: Color = Junk.mint, modifier: Modifier = Modifier) {
    // The label is uppercased for looks only; TalkBack reads the original so it doesn't spell out abbreviations.
    Text(
        text.uppercase(), modifier.semantics { heading(); contentDescription = text }, color = color, fontSize = 11.sp,
        fontWeight = FontWeight.Bold, letterSpacing = 1.6.sp,
    )
}

@Composable
fun Secondary(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier, color = Junk.secondary, style = MaterialTheme.typography.bodyMedium)
}

@Composable
fun PrimaryButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    Button(
        onClick, modifier.fillMaxWidth().height(52.dp), enabled = enabled, shape = RoundedCornerShape(18.dp),
        colors = ButtonDefaults.buttonColors(containerColor = Junk.mint, contentColor = Junk.ink, disabledContainerColor = Junk.raised, disabledContentColor = Junk.secondary),
    ) { Text(text, fontWeight = FontWeight.Bold) }
}

@Composable
fun SoftButton(text: String, modifier: Modifier = Modifier, color: Color = Junk.mint, enabled: Boolean = true, onClick: () -> Unit) {
    OutlinedButton(
        onClick, modifier, enabled = enabled, shape = RoundedCornerShape(16.dp),
        border = BorderStroke(1.dp, if (enabled) color.copy(alpha = 0.55f) else Junk.line),
        colors = ButtonDefaults.outlinedButtonColors(contentColor = color),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp),
    ) { Text(text, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis) }
}

@Composable
fun LinkRow(text: String, onClick: () -> Unit) {
    TextButton(onClick, modifier = Modifier.fillMaxWidth(), contentPadding = PaddingValues(vertical = 6.dp)) {
        Text(text, color = Junk.sky, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        Text("›", Modifier.clearAndSetSemantics {}, color = Junk.sky, fontSize = 20.sp)
    }
}

@Composable
fun ToggleRow(title: String, detail: String, checked: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    val on = stringResource(R.string.state_on)
    val off = stringResource(R.string.state_off)
    // The whole row is the switch: one TalkBack item that reads the title, the detail and On/Off, with a 48 dp target.
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp)
            .toggleable(checked, enabled = enabled, role = Role.Switch, onValueChange = onChange)
            .semantics { stateDescription = if (checked) on else off },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            if (detail.isNotBlank()) Text(detail, color = Junk.secondary, fontSize = 13.sp, lineHeight = 18.sp)
        }
        Switch(
            checked, null, enabled = enabled,
            colors = SwitchDefaults.colors(checkedTrackColor = Junk.mint, checkedThumbColor = Junk.ink, uncheckedTrackColor = Junk.raised, uncheckedThumbColor = Junk.secondary, uncheckedBorderColor = Junk.line),
        )
    }
}

@Composable
fun StatusPill(text: String, color: Color) {
    Row(
        Modifier.background(color.copy(alpha = 0.16f), RoundedCornerShape(50)).padding(horizontal = 12.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text, color = color, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun fieldColors() = OutlinedTextFieldDefaults.colors(
    focusedBorderColor = Junk.mint, unfocusedBorderColor = Junk.line, cursorColor = Junk.mint,
    focusedContainerColor = Junk.raised, unfocusedContainerColor = Junk.raised,
    focusedLabelColor = Junk.mint, unfocusedLabelColor = Junk.secondary,
)

@Composable
fun SiteKingsMark() {
    Row(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        Image(painterResource(R.drawable.ic_mark), contentDescription = null, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(8.dp))
        Text("BY SITEKINGS", color = Junk.secondary, fontSize = 11.sp, letterSpacing = 2.sp, fontWeight = FontWeight.Bold)
    }
}
