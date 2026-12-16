package ren.onekb.openuu

import android.app.Activity
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DesktopMac
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import java.util.UUID

private val BgObsidian = Color(0xFF09090B)
private val SurfaceCard = Color(0xFF121215)
private val SurfaceElevated = Color(0xFF16161A)
private val SurfaceInput = Color(0xFF1A1A20)
private val BorderHairline = Color(0xFF27272E)
private val DividerHairline = Color(0xFF232329)
private val TextPrimary = Color(0xFFF4F4F6)
private val TextSecondary = Color(0xFF8E8E98)
private val TextMuted = Color(0xFF63636E)
private val StatusOnline = Color(0xFF30D158)
private val StatusOffline = Color(0xFF52525B)
private val StatusDanger = Color(0xFFFF453A)

private data class HostRowItem(
    val key: String,
    val name: String,
    val subtitle: String,
    val isOnline: Boolean,
    val isTrusted: Boolean,
    val isFavorite: Boolean,
    val savedPin: String,
    val bookEntry: DeviceBookEntry?,
    val trustedPeer: TrustedPeer?,
    val lanPeer: DiscoveredPeer?,
    val connectAction: (String) -> Unit
)

@Composable
fun MainScreen(
    viewModel: OpenUUViewModel,
    isImmersiveFullscreen: Boolean = false,
    isLandscape: Boolean = false,
    onPickFile: () -> Unit,
    onRequestStartHost: () -> Unit = {}
) {
    val selectedTab by viewModel.selectedTab.collectAsState()
    val connectionPhase by viewModel.connectionPhase.collectAsState()
    val notificationBanner by viewModel.notificationBanner.collectAsState()
    val showUpdateDialog by viewModel.updater.showUpdateDialog.collectAsState()
    var showGlobalSettingsSheet by remember { mutableStateOf(false) }

    val showRemote = selectedTab == MainTab.REMOTE && connectionPhase.isConnected

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(if (isImmersiveFullscreen) Color.Black else BgObsidian)
    ) {
        if (showRemote) {
            RemoteWorkspaceView(
                viewModel = viewModel,
                isImmersiveFullscreen = isImmersiveFullscreen,
                isLandscape = isLandscape,
                onPickFile = onPickFile,
                onOpenGlobalSettings = { showGlobalSettingsSheet = true }
            )
        } else {
            HostsHomeScreen(
                viewModel = viewModel,
                onRequestStartHost = onRequestStartHost,
                onOpenGlobalSettings = { showGlobalSettingsSheet = true }
            )
        }

        AnimatedVisibility(
            visible = notificationBanner != null,
            enter = slideInVertically { -it } + fadeIn(),
            exit = slideOutVertically { -it } + fadeOut(),
            modifier = Modifier
                .align(Alignment.TopCenter)
                .then(if (isImmersiveFullscreen) Modifier else Modifier.statusBarsPadding())
                .padding(horizontal = 12.dp, vertical = 8.dp)
        ) {
            notificationBanner?.let { banner ->
                RemoteNotificationCard(
                    banner = banner,
                    onClick = {
                        viewModel.dismissNotificationBanner()
                        if (connectionPhase.isConnected) {
                            viewModel.enterRemoteWorkspace()
                        }
                    },
                    onDismiss = { viewModel.dismissNotificationBanner() }
                )
            }
        }
    }

    LaunchedEffect(showUpdateDialog) {
        if (showUpdateDialog && showGlobalSettingsSheet) {
            showGlobalSettingsSheet = false
        }
    }

    if (showGlobalSettingsSheet) {
        SettingsAndLogsSheet(
            viewModel = viewModel,
            onDismiss = { showGlobalSettingsSheet = false }
        )
    }

    if (showUpdateDialog) {
        SoftwareUpdateDialog(
            updater = viewModel.updater,
            onDismiss = { viewModel.updater.setShowUpdateDialog(false) }
        )
    }
}

@Composable
private fun RemoteNotificationCard(
    banner: RemoteNotificationBanner,
    onClick: () -> Unit,
    onDismiss: () -> Unit
) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(10.dp),
        color = SurfaceElevated,
        border = BorderStroke(0.5.dp, BorderHairline),
        shadowElevation = 6.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Icon(
                imageVector = Icons.Rounded.Notifications,
                contentDescription = null,
                tint = TextPrimary,
                modifier = Modifier.size(18.dp)
            )
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = banner.title,
                    style = MaterialTheme.typography.titleSmall,
                    color = TextPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val detail = listOf(banner.subtitle, banner.body).filter { it.isNotBlank() }.joinToString(" · ")
                if (detail.isNotEmpty()) {
                    Text(
                        text = detail,
                        style = MaterialTheme.typography.bodySmall,
                        color = TextSecondary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
            IconButton(onClick = onDismiss, modifier = Modifier.size(26.dp)) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = tr("a11y.close_notif"),
                    tint = TextSecondary,
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

private enum class HomeRoleTab(private val labelKey: String) {
    CONTROLLER("role.controller"),
    HOST("role.host");

    val label: String get() = L10n.t(labelKey)
}

@Composable
private fun HostsHomeScreen(
    viewModel: OpenUUViewModel,
    onRequestStartHost: () -> Unit = {},
    onOpenGlobalSettings: () -> Unit = {}
) {
    val context = LocalContext.current
    val connectionPhase by viewModel.connectionPhase.collectAsState()
    val linkBadge by viewModel.linkBadge.collectAsState()
    val discoveredPeers by viewModel.discoveredPeers.collectAsState()
    val identity by viewModel.identity.collectAsState()
    val deviceBook by viewModel.deviceBook.collectAsState()
    val probeResults by viewModel.probeResults.collectAsState()
    val hostState by viewModel.localHostState.collectAsState()
    val releaseInfo by viewModel.updater.releaseInfo.collectAsState()

    var activeRoleTab by remember { mutableStateOf(HomeRoleTab.CONTROLLER) }
    var editingEntry by remember { mutableStateOf<DeviceBookEntry?>(null) }
    var showEditDialog by remember { mutableStateOf(false) }
    var pinPromptHost by remember { mutableStateOf<HostRowItem?>(null) }
    var pinPromptIsReauth by remember { mutableStateOf(false) }
    var pendingReauthHost by remember { mutableStateOf<HostRowItem?>(null) }
    var copiedLocalCode by remember { mutableStateOf(false) }
    var lastRootBackPressMs by remember { mutableLongStateOf(0L) }

    var targetField by remember { mutableStateOf(TextFieldValue("")) }
    var manualPin by remember { mutableStateOf("") }
    var showManualPin by remember { mutableStateOf(false) }

    BackHandler(enabled = true) {
        when {
            pinPromptHost != null -> {
                pinPromptHost = null
                pinPromptIsReauth = false
            }
            showEditDialog -> showEditDialog = false
            connectionPhase is ConnectionPhase.Connecting -> viewModel.disconnect()
            activeRoleTab != HomeRoleTab.CONTROLLER -> activeRoleTab = HomeRoleTab.CONTROLLER
            else -> {
                val now = System.currentTimeMillis()
                if (now - lastRootBackPressMs <= 2000L) {
                    (context as? Activity)?.moveTaskToBack(true)
                } else {
                    lastRootBackPressMs = now
                    Toast.makeText(context, L10n.t("home.back_exit_toast"), Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    LaunchedEffect(Unit) {
        viewModel.probeDeviceBookOnline()
    }

    LaunchedEffect(connectionPhase) {
        when (val phase = connectionPhase) {
            is ConnectionPhase.Error -> {
                val host = pendingReauthHost
                if (phase.isAuthRejected && host != null) {
                    pendingReauthHost = null
                    pinPromptIsReauth = true
                    pinPromptHost = host
                }
            }
            is ConnectionPhase.Connected -> {
                pendingReauthHost = null
            }
            else -> Unit
        }
    }

    LaunchedEffect(copiedLocalCode) {
        if (copiedLocalCode) {
            delay(1400L)
            copiedLocalCode = false
        }
    }

    val currentLang = LocalAppLanguage.current
    val hostRows = remember(currentLang, discoveredPeers, deviceBook, identity.trustedPeers, probeResults) {
        buildUnifiedHostRows(
            lanPeers = discoveredPeers,
            deviceBook = deviceBook,
            trustedPeers = identity.trustedPeers,
            probeResults = probeResults,
            viewModel = viewModel
        )
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
    ) {
    LazyColumn(
        modifier = Modifier
            .weight(1f)
            .fillMaxWidth(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        // 1. Industrial Top Bar
        item {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(
                    modifier = Modifier.weight(1f),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    Image(
                        painter = painterResource(id = R.drawable.openuu_brand_icon),
                        contentDescription = "OpenUU",
                        contentScale = ContentScale.Fit,
                        modifier = Modifier
                            .size(30.dp)
                            .clip(RoundedCornerShape(7.dp))
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        Text(
                            text = "OpenUU",
                            fontSize = 18.sp,
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = (-0.4).sp,
                            color = TextPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            Text(
                                text = AppUpdater.displayVersion,
                                fontFamily = FontFamily.Monospace,
                                fontSize = 10.sp,
                                color = TextMuted,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            if (AppUpdater.isBeta) {
                                BetaVersionTag(compact = true)
                            }
                        }
                        if (releaseInfo?.hasUpdate == true) {
                            Text(
                                text = tr("home.new_version_pill", releaseInfo!!.tagName),
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = Color(0xFFFF9F0A),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.clickable {
                                    viewModel.updater.setShowUpdateDialog(true)
                                }
                            )
                        }
                    }
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    val codeText = identity.formattedCode.ifBlank { identity.deviceCode }
                    if (codeText.isNotBlank()) {
                        Surface(
                            onClick = {
                                viewModel.copyToLocalClipboard(L10n.t("home.local_code_label"), codeText)
                                copiedLocalCode = true
                            },
                            color = SurfaceElevated,
                            shape = RoundedCornerShape(8.dp),
                            border = BorderStroke(0.5.dp, BorderHairline)
                        ) {
                            Text(
                                text = if (copiedLocalCode) tr("home.local_code_copied", codeText) else tr("home.local_code_chip", codeText),
                                fontFamily = FontFamily.Monospace,
                                fontSize = 11.5.sp,
                                color = if (copiedLocalCode) StatusOnline else TextPrimary,
                                maxLines = 1,
                                softWrap = false,
                                modifier = Modifier.padding(horizontal = 9.dp, vertical = 7.dp)
                            )
                        }
                    }

                    Surface(
                        onClick = onOpenGlobalSettings,
                        color = SurfaceElevated,
                        shape = RoundedCornerShape(8.dp),
                        border = BorderStroke(0.5.dp, BorderHairline)
                    ) {
                        Box(
                            modifier = Modifier.size(36.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Tune,
                                contentDescription = tr("a11y.settings_logs"),
                                tint = TextPrimary,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }
        }

        // 2. Active Session / Connecting / Error Banner (Controller tab)
        if (activeRoleTab == HomeRoleTab.CONTROLLER && connectionPhase !is ConnectionPhase.Idle) {
            item {
                SessionStatusBanner(
                    phase = connectionPhase,
                    linkBadge = linkBadge,
                    onEnterRemote = { viewModel.enterRemoteWorkspace() },
                    onDisconnect = { viewModel.disconnect() },
                    onDismissError = { viewModel.clearConnectionError() }
                )
            }
        }

        if (activeRoleTab == HomeRoleTab.HOST) {
            // Host tab: Local Controlled Host Card (Android as Host)
            item {
                LocalAndroidHostCard(
                    viewModel = viewModel,
                    onRequestStartHost = onRequestStartHost
                )
            }
        } else {
        // 3. Available Hosts Unified Grouped List
        item {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        text = tr("home.available_hosts"),
                        style = MaterialTheme.typography.labelMedium,
                        color = TextSecondary,
                        modifier = Modifier.padding(start = 2.dp)
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        IconButton(
                            onClick = { viewModel.probeDeviceBookOnline() },
                            modifier = Modifier.size(28.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Refresh,
                                contentDescription = tr("a11y.probe_online"),
                                tint = TextSecondary,
                                modifier = Modifier.size(16.dp)
                            )
                        }
                        Surface(
                            onClick = {
                                editingEntry = null
                                showEditDialog = true
                            },
                            color = SurfaceElevated,
                            shape = RoundedCornerShape(7.dp),
                            border = BorderStroke(0.5.dp, BorderHairline)
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Add,
                                    contentDescription = null,
                                    tint = TextPrimary,
                                    modifier = Modifier.size(13.dp)
                                )
                                Text(
                                    text = tr("btn.add"),
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = TextPrimary
                                )
                            }
                        }
                    }
                }

                Surface(
                    color = SurfaceCard,
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(0.5.dp, BorderHairline),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    if (hostRows.isEmpty()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 14.dp, vertical = 18.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(15.dp),
                                strokeWidth = 1.6.dp,
                                color = TextSecondary
                            )
                            Text(
                                text = tr("home.scanning_hint"),
                                style = MaterialTheme.typography.bodySmall,
                                color = TextSecondary
                            )
                        }
                    } else {
                        Column(modifier = Modifier.fillMaxWidth()) {
                            hostRows.forEachIndexed { idx, row ->
                                HostListRow(
                                    item = row,
                                    onTap = {
                                        if (row.isTrusted || row.savedPin.isNotBlank()) {
                                            pendingReauthHost = row
                                            row.connectAction(if (row.isTrusted) "" else row.savedPin)
                                        } else {
                                            pendingReauthHost = null
                                            pinPromptIsReauth = false
                                            pinPromptHost = row
                                        }
                                    },
                                    onToggleFavorite = row.bookEntry?.let { entry ->
                                        { viewModel.toggleDeviceFavorite(entry.id) }
                                    },
                                    onEdit = row.bookEntry?.let { entry ->
                                        {
                                            editingEntry = entry
                                            showEditDialog = true
                                        }
                                    },
                                    onSaveLanPeer = if (row.bookEntry == null && row.lanPeer != null) {
                                        {
                                            val lp = row.lanPeer
                                            val tgt = lp.deviceCode.takeIf { it.length == 9 } ?: lp.primaryAddress
                                            viewModel.upsertDeviceBookEntry(
                                                DeviceBookEntry(
                                                    id = UUID.randomUUID().toString(),
                                                    alias = lp.deviceName,
                                                    target = tgt,
                                                    port = lp.port,
                                                    remoteDeviceId = lp.deviceId,
                                                    deviceCode = lp.deviceCode
                                                )
                                            )
                                        }
                                    } else {
                                        null
                                    },
                                    onRevokeTrust = row.trustedPeer?.let { tp ->
                                        { viewModel.removeTrustedPeer(tp.deviceId) }
                                    },
                                    onDelete = row.bookEntry?.let { entry ->
                                        { viewModel.deleteDeviceBookEntry(entry.id) }
                                    }
                                )
                                if (idx < hostRows.lastIndex) {
                                    HorizontalDivider(
                                        thickness = 0.5.dp,
                                        color = DividerHairline,
                                        modifier = Modifier.padding(start = 32.dp)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        // 4. Manual Connect Card
        item {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = tr("home.manual_connect"),
                    style = MaterialTheme.typography.labelMedium,
                    color = TextSecondary,
                    modifier = Modifier.padding(start = 2.dp)
                )

                Surface(
                    color = SurfaceCard,
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(0.5.dp, BorderHairline),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        OutlinedTextField(
                            value = targetField,
                            onValueChange = { targetField = formatTargetTextFieldValue(it, targetField.text) },
                            placeholder = {
                                Text(
                                    text = tr("home.target_placeholder"),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = TextMuted
                                )
                            },
                            singleLine = true,
                            shape = RoundedCornerShape(9.dp),
                            modifier = Modifier.fillMaxWidth(),
                            trailingIcon = {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    modifier = Modifier.padding(end = 6.dp)
                                ) {
                                    if (targetField.text.isNotEmpty()) {
                                        IconButton(
                                            onClick = { targetField = TextFieldValue("") },
                                            modifier = Modifier.size(28.dp)
                                        ) {
                                            Icon(
                                                imageVector = Icons.Rounded.Close,
                                                contentDescription = tr("a11y.clear"),
                                                tint = TextSecondary,
                                                modifier = Modifier.size(16.dp)
                                            )
                                        }
                                    }
                                    TextButton(
                                        onClick = {
                                            val pasted = DeviceBookRepository.formatTargetInput(
                                                viewModel.readLocalClipboardText().trim()
                                            )
                                            if (pasted.isNotEmpty()) {
                                                targetField = TextFieldValue(pasted, TextRange(pasted.length))
                                            }
                                        },
                                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                                    ) {
                                        Text(
                                            text = tr("btn.paste"),
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = TextPrimary
                                        )
                                    }
                                }
                            },
                            colors = industrialTextFieldColors()
                        )

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            OutlinedTextField(
                                value = manualPin,
                                onValueChange = { manualPin = it },
                                placeholder = {
                                    Text(
                                        text = tr("home.pin_placeholder"),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = TextMuted
                                    )
                                },
                                singleLine = true,
                                visualTransformation = if (showManualPin) VisualTransformation.None else PasswordVisualTransformation(),
                                trailingIcon = {
                                    IconButton(
                                        onClick = { showManualPin = !showManualPin },
                                        modifier = Modifier.size(32.dp)
                                    ) {
                                        Icon(
                                            imageVector = if (showManualPin) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                                            contentDescription = if (showManualPin) tr("a11y.hide_pw") else tr("a11y.show_pw"),
                                            tint = TextSecondary,
                                            modifier = Modifier.size(18.dp)
                                        )
                                    }
                                },
                                shape = RoundedCornerShape(9.dp),
                                keyboardOptions = KeyboardOptions(
                                    keyboardType = KeyboardType.Password,
                                    imeAction = ImeAction.Go
                                ),
                                keyboardActions = KeyboardActions(
                                    onGo = {
                                        if (targetField.text.isNotBlank() && !connectionPhase.isConnecting) {
                                            pendingReauthHost = null
                                            viewModel.connectSmart(targetField.text, OpenUUConstants.DEFAULT_PORT, manualPin)
                                        }
                                    }
                                ),
                                modifier = Modifier.weight(1f),
                                colors = industrialTextFieldColors()
                            )

                            Button(
                                onClick = {
                                    pendingReauthHost = null
                                    viewModel.connectSmart(
                                        target = targetField.text,
                                        defaultPort = OpenUUConstants.DEFAULT_PORT,
                                        pin = manualPin
                                    )
                                },
                                enabled = targetField.text.isNotBlank() && !connectionPhase.isConnecting,
                                shape = RoundedCornerShape(9.dp),
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = TextPrimary,
                                    contentColor = BgObsidian,
                                    disabledContainerColor = Color(0xFF27272F),
                                    disabledContentColor = TextMuted
                                ),
                                contentPadding = PaddingValues(horizontal = 18.dp, vertical = 14.dp)
                            ) {
                                Text(
                                    if (connectionPhase.isConnecting) tr("btn.connecting") else tr("btn.connect"),
                                    fontWeight = FontWeight.SemiBold,
                                    fontSize = 14.sp
                                )
                            }
                        }
                    }
                }
            }
        }
        }
    }

    // Bottom Role Tab Bar (控制端 / 被控端)
    Surface(
        color = SurfaceCard,
        border = BorderStroke(0.5.dp, BorderHairline),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            HomeRoleTab.entries.forEach { tab ->
                val selected = activeRoleTab == tab
                val showLiveDot = tab == HomeRoleTab.HOST && hostState.isRunning
                Surface(
                    onClick = { activeRoleTab = tab },
                    color = if (selected) SurfaceElevated else Color.Transparent,
                    shape = RoundedCornerShape(10.dp),
                    border = if (selected) BorderStroke(0.5.dp, BorderHairline) else null,
                    modifier = Modifier.weight(1f)
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 10.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = if (tab == HomeRoleTab.CONTROLLER) {
                                Icons.Rounded.DesktopMac
                            } else {
                                Icons.Rounded.PhoneAndroid
                            },
                            contentDescription = tab.label,
                            tint = if (selected) TextPrimary else TextMuted,
                            modifier = Modifier.size(17.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(
                            text = tab.label,
                            fontSize = 13.5.sp,
                            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                            color = if (selected) TextPrimary else TextMuted
                        )
                        if (showLiveDot) {
                            Spacer(modifier = Modifier.width(6.dp))
                            Box(
                                modifier = Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(StatusOnline)
                            )
                        }
                    }
                }
            }
        }
    }
    }

    pinPromptHost?.let { host ->
        PinPromptDialog(
            hostName = host.name,
            isReauth = pinPromptIsReauth,
            onDismiss = {
                pinPromptHost = null
                pinPromptIsReauth = false
            },
            onConfirm = { enteredPin ->
                pinPromptHost = null
                pinPromptIsReauth = false
                pendingReauthHost = null
                host.connectAction(enteredPin)
            }
        )
    }

    if (showEditDialog) {
        DeviceBookEditDialog(
            initial = editingEntry,
            onDismiss = { showEditDialog = false },
            onSave = { updated ->
                viewModel.upsertDeviceBookEntry(updated)
                showEditDialog = false
            }
        )
    }
}

@Composable
private fun SessionStatusBanner(
    phase: ConnectionPhase,
    linkBadge: String,
    onEnterRemote: () -> Unit,
    onDisconnect: () -> Unit,
    onDismissError: () -> Unit
) {
    val isError = phase is ConnectionPhase.Error
    Surface(
        color = if (isError) Color(0xFF1F1214) else SurfaceElevated,
        shape = RoundedCornerShape(10.dp),
        border = BorderStroke(0.5.dp, if (isError) Color(0xFF4C1D24) else BorderHairline),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            when (phase) {
                is ConnectionPhase.Connected -> {
                    Box(
                        modifier = Modifier
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(StatusOnline)
                    )
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = tr("home.controlling", phase.hostName),
                            style = MaterialTheme.typography.titleSmall,
                            color = TextPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        if (linkBadge.isNotBlank()) {
                            Text(
                                text = linkBadge,
                                fontFamily = FontFamily.Monospace,
                                fontSize = 11.sp,
                                color = TextSecondary,
                                maxLines = 1
                            )
                        }
                    }
                    Button(
                        onClick = onEnterRemote,
                        shape = RoundedCornerShape(8.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = TextPrimary,
                            contentColor = BgObsidian
                        ),
                        contentPadding = PaddingValues(horizontal = 11.dp, vertical = 6.dp)
                    ) {
                        Text(tr("home.enter_screen"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    }
                    OutlinedButton(
                        onClick = onDisconnect,
                        shape = RoundedCornerShape(8.dp),
                        border = BorderStroke(0.5.dp, BorderHairline),
                        colors = ButtonDefaults.outlinedButtonColors(contentColor = TextSecondary),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp)
                    ) {
                        Text(tr("btn.disconnect"), fontSize = 12.sp)
                    }
                }

                is ConnectionPhase.Connecting -> {
                    var elapsedSec by remember { mutableStateOf(0) }
                    LaunchedEffect(Unit) {
                        elapsedSec = 0
                        while (true) {
                            delay(1000L)
                            elapsedSec += 1
                        }
                    }

                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        strokeWidth = 1.8.dp,
                        color = Color(0xFFFF9F0A)
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Text(
                                text = tr("home.connecting_title"),
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = Color(0xFFFF9F0A)
                            )
                            if (elapsedSec > 0) {
                                Text(
                                    text = tr("home.waited_sec", elapsedSec),
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 11.sp,
                                    color = TextSecondary
                                )
                            }
                        }
                        Text(
                            text = phase.detail,
                            style = MaterialTheme.typography.bodySmall,
                            color = TextPrimary,
                            maxLines = 3,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    TextButton(
                        onClick = onDisconnect,
                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp)
                    ) {
                        Text(tr("btn.cancel"), fontSize = 12.sp, color = TextSecondary)
                    }
                }

                is ConnectionPhase.Error -> {
                    Icon(
                        imageVector = Icons.Rounded.ErrorOutline,
                        contentDescription = null,
                        tint = StatusDanger,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        text = phase.reason,
                        style = MaterialTheme.typography.bodySmall,
                        color = Color(0xFFFF8A80),
                        modifier = Modifier.weight(1f)
                    )
                    IconButton(onClick = onDismissError, modifier = Modifier.size(26.dp)) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = tr("a11y.dismiss"),
                            tint = TextSecondary,
                            modifier = Modifier.size(15.dp)
                        )
                    }
                }

                ConnectionPhase.Idle -> Unit
            }
        }
    }
}

@Composable
private fun HostListRow(
    item: HostRowItem,
    onTap: () -> Unit,
    onToggleFavorite: (() -> Unit)?,
    onEdit: (() -> Unit)?,
    onSaveLanPeer: (() -> Unit)?,
    onRevokeTrust: (() -> Unit)?,
    onDelete: (() -> Unit)?
) {
    var menuExpanded by remember { mutableStateOf(false) }
    val hasMenu = onEdit != null || onRevokeTrust != null || onDelete != null || onSaveLanPeer != null

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onTap)
            .padding(start = 14.dp, end = 6.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Box(
            modifier = Modifier
                .size(7.dp)
                .clip(CircleShape)
                .background(if (item.isOnline) StatusOnline else StatusOffline)
        )

        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                Text(
                    text = item.name,
                    style = MaterialTheme.typography.titleSmall,
                    color = TextPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (item.isFavorite) {
                    Icon(
                        imageVector = Icons.Rounded.Star,
                        contentDescription = null,
                        tint = Color(0xFFA1A1AA),
                        modifier = Modifier.size(13.dp)
                    )
                }
            }
            Text(
                text = item.subtitle,
                fontFamily = FontFamily.Monospace,
                fontSize = 11.5.sp,
                color = TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        if (hasMenu) {
            Box {
                IconButton(
                    onClick = { menuExpanded = true },
                    modifier = Modifier.size(34.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.MoreHoriz,
                        contentDescription = tr("a11y.more_actions"),
                        tint = TextSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
                DropdownMenu(
                    expanded = menuExpanded,
                    onDismissRequest = { menuExpanded = false },
                    containerColor = SurfaceElevated
                ) {
                    onToggleFavorite?.let { action ->
                        DropdownMenuItem(
                            text = { Text(if (item.isFavorite) tr("menu.unpin_host") else tr("menu.pin_host"), color = TextPrimary) },
                            onClick = { menuExpanded = false; action() }
                        )
                    }
                    onEdit?.let { action ->
                        DropdownMenuItem(
                            text = { Text(tr("menu.edit_host"), color = TextPrimary) },
                            onClick = { menuExpanded = false; action() }
                        )
                    }
                    onSaveLanPeer?.let { action ->
                        DropdownMenuItem(
                            text = { Text(tr("menu.save_to_list"), color = TextPrimary) },
                            onClick = { menuExpanded = false; action() }
                        )
                    }
                    onRevokeTrust?.let { action ->
                        DropdownMenuItem(
                            text = { Text(tr("menu.revoke_trust"), color = StatusDanger) },
                            onClick = { menuExpanded = false; action() }
                        )
                    }
                    onDelete?.let { action ->
                        DropdownMenuItem(
                            text = { Text(tr("menu.delete_host"), color = StatusDanger) },
                            onClick = { menuExpanded = false; action() }
                        )
                    }
                }
            }
        }
    }
}

private fun buildUnifiedHostRows(
    lanPeers: List<DiscoveredPeer>,
    deviceBook: List<DeviceBookEntry>,
    trustedPeers: List<TrustedPeer>,
    probeResults: Map<String, DeviceProbeResult>,
    viewModel: OpenUUViewModel
): List<HostRowItem> {
    val rows = mutableListOf<HostRowItem>()
    val consumedBookIds = mutableSetOf<String>()
    val consumedTrustedIds = mutableSetOf<String>()

    fun findTrusted(deviceId: String, deviceCode: String): TrustedPeer? {
        val normCode = deviceCode.filter { it.isDigit() }
        return trustedPeers.firstOrNull { tp ->
            (deviceId.isNotBlank() && tp.deviceId == deviceId) ||
                (normCode.length == 9 && tp.deviceCode.filter { it.isDigit() } == normCode)
        }
    }

    fun findBookEntry(deviceId: String, deviceCode: String, ip: String): DeviceBookEntry? {
        val normCode = deviceCode.filter { it.isDigit() }
        return deviceBook.firstOrNull { d ->
            (deviceId.isNotBlank() && d.remoteDeviceId == deviceId) ||
                (normCode.length == 9 && d.deviceCode.filter { it.isDigit() } == normCode) ||
                (ip.isNotBlank() && d.target == ip)
        }
    }

    // 1. LAN Discovered Peers (always online, green dot)
    for (peer in lanPeers) {
        val trusted = findTrusted(peer.deviceId, peer.deviceCode)
        val book = findBookEntry(peer.deviceId, peer.deviceCode, peer.primaryAddress)
        trusted?.let { consumedTrustedIds.add(it.deviceId) }
        book?.let { consumedBookIds.add(it.id) }

        val subtitle = buildString {
            append(L10n.t("home.lan_prefix"))
            append(peer.primaryAddress.ifBlank { peer.deviceCode.ifBlank { L10n.t("online.short") } })
            if (trusted != null) append(" · ${L10n.t("home.trusted_tag")}")
        }
        rows.add(
            HostRowItem(
                key = "lan_${peer.deviceId.ifBlank { "${peer.primaryAddress}:${peer.port}" }}",
                name = book?.alias?.ifBlank { peer.deviceName } ?: peer.deviceName,
                subtitle = subtitle,
                isOnline = true,
                isTrusted = trusted != null,
                isFavorite = book?.favorite == true,
                savedPin = book?.savedPin.orEmpty(),
                bookEntry = book,
                trustedPeer = trusted,
                lanPeer = peer,
                connectAction = { pin ->
                    val smartTarget = peer.deviceCode.takeIf { it.filter(Char::isDigit).length == 9 }
                        ?: peer.endpointId.takeIf { it.isNotBlank() }
                        ?: book?.target?.takeIf { it.isNotBlank() }
                        ?: trusted?.connectTarget?.takeIf { it.isNotBlank() }
                        ?: peer.deviceId.takeIf { it.isNotBlank() }
                        ?: peer.primaryAddress
                    if (smartTarget.isNotBlank()) {
                        // Prefer connectSmart so LAN direct (<2ms) is tried first and seamlessly
                        // falls back to Iroh P2P/Relay if LAN UDP is blocked or multi-NIC (#33).
                        viewModel.connectSmart(smartTarget, peer.port, pin)
                    } else if (peer.primaryAddress.isNotBlank()) {
                        viewModel.connectDirect(peer.primaryAddress, peer.port, pin)
                    }
                }
            )
        )
    }

    // 2. Saved Device Book Entries
    for (entry in deviceBook) {
        if (entry.id in consumedBookIds) continue
        val trusted = findTrusted(entry.remoteDeviceId, entry.deviceCode.ifBlank { entry.target })
        trusted?.let { consumedTrustedIds.add(it.deviceId) }
        val probe = probeResults[entry.id]

        val subtitle = buildList {
            add(entry.displayTarget)
            if (trusted != null) {
                add(L10n.t("home.trusted_tag"))
            }
            if (probe != null && probe.online) {
                add(probe.label)
            }
        }.joinToString(" · ")

        rows.add(
            HostRowItem(
                key = "book_${entry.id}",
                name = entry.alias,
                subtitle = subtitle,
                isOnline = probe?.online == true,
                isTrusted = trusted != null,
                isFavorite = entry.favorite,
                savedPin = entry.savedPin,
                bookEntry = entry,
                trustedPeer = trusted,
                lanPeer = null,
                connectAction = { pin ->
                    viewModel.connectSmart(entry.target, entry.port, pin)
                }
            )
        )
    }

    // 3. Any Trusted Peers not already represented
    for (tp in trustedPeers) {
        if (tp.deviceId in consumedTrustedIds) continue
        val codeLabel = tp.deviceCode.takeIf { it.length == 9 }
            ?.let { "${it.substring(0, 3)} ${it.substring(3, 6)} ${it.substring(6, 9)}" }
            ?: tp.deviceId.take(12)
        rows.add(
            HostRowItem(
                key = "trusted_${tp.deviceId.ifBlank { tp.endpointId }}",
                name = tp.deviceName,
                subtitle = L10n.t("home.trusted_subtitle", codeLabel),
                isOnline = false,
                isTrusted = true,
                isFavorite = false,
                savedPin = "",
                bookEntry = null,
                trustedPeer = tp,
                lanPeer = null,
                connectAction = { pin ->
                    viewModel.connectSmart(tp.connectTarget, OpenUUConstants.DEFAULT_PORT, pin)
                }
            )
        )
    }

    return rows
}

@Composable
private fun PinPromptDialog(
    hostName: String,
    isReauth: Boolean = false,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit
) {
    var pin by remember { mutableStateOf("") }
    var showPin by remember { mutableStateOf(false) }
    val focusRequester = remember { FocusRequester() }

    LaunchedEffect(Unit) {
        delay(80L)
        focusRequester.requestFocus()
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = SurfaceCard,
        title = {
            Text(
                text = tr("pin.connect_to", hostName),
                style = MaterialTheme.typography.titleMedium,
                color = TextPrimary
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = tr(if (isReauth) "pin.reauth_desc" else "pin.prompt_desc"),
                    style = MaterialTheme.typography.bodySmall,
                    color = TextSecondary
                )
                OutlinedTextField(
                    value = pin,
                    onValueChange = { pin = it },
                    placeholder = { Text(tr("pin.field_placeholder"), color = TextMuted) },
                    singleLine = true,
                    visualTransformation = if (showPin) VisualTransformation.None else PasswordVisualTransformation(),
                    trailingIcon = {
                        IconButton(
                            onClick = { showPin = !showPin },
                            modifier = Modifier.size(32.dp)
                        ) {
                            Icon(
                                imageVector = if (showPin) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                                contentDescription = if (showPin) tr("a11y.hide_pw") else tr("a11y.show_pw"),
                                tint = TextSecondary,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    },
                    shape = RoundedCornerShape(9.dp),
                    keyboardOptions = KeyboardOptions(
                        keyboardType = KeyboardType.Password,
                        imeAction = ImeAction.Done
                    ),
                    keyboardActions = KeyboardActions(onDone = { onConfirm(pin) }),
                    modifier = Modifier
                        .fillMaxWidth()
                        .focusRequester(focusRequester),
                    colors = industrialTextFieldColors()
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(tr("btn.cancel"), color = TextSecondary)
            }
        },
        confirmButton = {
            Button(
                onClick = { onConfirm(pin) },
                shape = RoundedCornerShape(8.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = TextPrimary,
                    contentColor = BgObsidian
                )
            ) {
                Text(tr("btn.connect"), fontWeight = FontWeight.SemiBold)
            }
        }
    )
}

@Composable
private fun DeviceBookEditDialog(
    initial: DeviceBookEntry?,
    onDismiss: () -> Unit,
    onSave: (DeviceBookEntry) -> Unit
) {
    var alias by remember(initial) { mutableStateOf(initial?.alias.orEmpty()) }
    var targetField by remember(initial) {
        val formatted = DeviceBookRepository.formatTargetInput(initial?.target.orEmpty())
        mutableStateOf(TextFieldValue(formatted, TextRange(formatted.length)))
    }
    var portText by remember(initial) {
        mutableStateOf((initial?.port ?: OpenUUConstants.DEFAULT_PORT).toString())
    }
    var savedPin by remember(initial) { mutableStateOf(initial?.savedPin.orEmpty()) }
    var showSavedPin by remember { mutableStateOf(false) }
    var favorite by remember(initial) { mutableStateOf(initial?.favorite ?: false) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = SurfaceCard,
        title = {
            Text(
                text = if (initial == null) tr("editor.add_title") else tr("editor.edit_title"),
                style = MaterialTheme.typography.titleMedium,
                color = TextPrimary
            )
        },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                OutlinedTextField(
                    value = alias,
                    onValueChange = { alias = it },
                    label = { Text(tr("editor.alias_label")) },
                    singleLine = true,
                    shape = RoundedCornerShape(9.dp),
                    modifier = Modifier.fillMaxWidth(),
                    colors = industrialTextFieldColors()
                )
                OutlinedTextField(
                    value = targetField,
                    onValueChange = { targetField = formatTargetTextFieldValue(it, targetField.text) },
                    label = { Text(tr("editor.target_label")) },
                    singleLine = true,
                    shape = RoundedCornerShape(9.dp),
                    modifier = Modifier.fillMaxWidth(),
                    colors = industrialTextFieldColors()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = portText,
                        onValueChange = { portText = it.filter { ch -> ch.isDigit() } },
                        label = { Text(tr("editor.port_label")) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        shape = RoundedCornerShape(9.dp),
                        modifier = Modifier.weight(0.9f),
                        colors = industrialTextFieldColors()
                    )
                    OutlinedTextField(
                        value = savedPin,
                        onValueChange = { savedPin = it },
                        label = { Text(tr("editor.pin_label")) },
                        singleLine = true,
                        visualTransformation = if (showSavedPin) VisualTransformation.None else PasswordVisualTransformation(),
                        trailingIcon = {
                            IconButton(
                                onClick = { showSavedPin = !showSavedPin },
                                modifier = Modifier.size(28.dp)
                            ) {
                                Icon(
                                    imageVector = if (showSavedPin) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                                    contentDescription = if (showSavedPin) tr("a11y.hide_pw") else tr("a11y.show_pw"),
                                    tint = TextSecondary,
                                    modifier = Modifier.size(17.dp)
                                )
                            }
                        },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        shape = RoundedCornerShape(9.dp),
                        modifier = Modifier.weight(1.3f),
                        colors = industrialTextFieldColors()
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(tr("editor.pin_toggle"), style = MaterialTheme.typography.bodyMedium, color = TextPrimary)
                    Switch(checked = favorite, onCheckedChange = { favorite = it })
                }
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(tr("btn.cancel"), color = TextSecondary)
            }
        },
        confirmButton = {
            Button(
                enabled = DeviceBookRepository.sanitizeTargetForUse(targetField.text).isNotBlank(),
                shape = RoundedCornerShape(8.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = TextPrimary,
                    contentColor = BgObsidian
                ),
                onClick = {
                    val port = portText.toIntOrNull()?.coerceIn(1, 65535) ?: OpenUUConstants.DEFAULT_PORT
                    val cleanTarget = DeviceBookRepository.sanitizeTargetForUse(targetField.text)
                    onSave(
                        (initial ?: DeviceBookEntry(UUID.randomUUID().toString(), "", "")).copy(
                            alias = alias.trim().ifBlank { cleanTarget },
                            target = cleanTarget,
                            port = port,
                            savedPin = savedPin.trim(),
                            favorite = favorite
                        )
                    )
                }
            ) {
                Text(tr("btn.save"), fontWeight = FontWeight.SemiBold)
            }
        }
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SettingsAndLogsSheet(
    viewModel: OpenUUViewModel,
    onDismiss: () -> Unit
) {
    val identity by viewModel.identity.collectAsState()
    val logs by viewModel.logs.collectAsState()
    val streamQualityPreset by viewModel.streamQualityPreset.collectAsState()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var coordUrl by remember(identity.wanConfig) { mutableStateOf(identity.wanConfig.coordUrl) }
    var relayUrl by remember(identity.wanConfig) { mutableStateOf(identity.wanConfig.relayUrl) }
    var relayAuthToken by remember(identity.wanConfig) { mutableStateOf(identity.wanConfig.relayAuthToken) }
    var allowInsecureTls by remember(identity.wanConfig) { mutableStateOf(identity.wanConfig.allowInsecureTls) }
    var savedFeedback by remember { mutableStateOf(false) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = SurfaceCard,
        contentColor = TextPrimary
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp)
                .padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(tr("settings.title"), style = MaterialTheme.typography.titleMedium, color = TextPrimary)
                IconButton(
                    onClick = { viewModel.refreshIdentityAndDeviceBook() },
                    modifier = Modifier.size(30.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = tr("a11y.refresh"),
                        tint = TextSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            // Language Selector block
            val appLangSelection by viewModel.appLanguage.collectAsState()
            var langMenuExpanded by remember { mutableStateOf(false) }
            Surface(
                color = SurfaceElevated,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(0.5.dp, BorderHairline),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { langMenuExpanded = true }
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(tr("lang.section_title"), style = MaterialTheme.typography.labelSmall, color = TextSecondary)
                    Box {
                        Surface(
                            color = BgObsidian,
                            shape = RoundedCornerShape(8.dp),
                            border = BorderStroke(0.5.dp, BorderHairline)
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Text(
                                    text = if (appLangSelection == AppLanguage.SYSTEM) tr("lang.follow_system") else appLangSelection.displayName,
                                    fontSize = 12.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = TextPrimary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text("▾", fontSize = 11.sp, color = TextSecondary)
                            }
                        }
                        DropdownMenu(
                            expanded = langMenuExpanded,
                            onDismissRequest = { langMenuExpanded = false }
                        ) {
                            AppLanguage.entries.forEach { option ->
                                val selected = appLangSelection == option
                                DropdownMenuItem(
                                    text = {
                                        Text(
                                            text = if (option == AppLanguage.SYSTEM) tr("lang.follow_system") else option.displayName,
                                            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                            color = if (selected) StatusOnline else TextPrimary
                                        )
                                    },
                                    trailingIcon = if (selected) {
                                        {
                                            Icon(
                                                imageVector = Icons.Rounded.Check,
                                                contentDescription = null,
                                                tint = StatusOnline,
                                                modifier = Modifier.size(16.dp)
                                            )
                                        }
                                    } else null,
                                    onClick = {
                                        viewModel.setAppLanguage(option)
                                        langMenuExpanded = false
                                    }
                                )
                            }
                        }
                    }
                }
            }

            // Local Identity block
            Surface(
                color = SurfaceElevated,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(0.5.dp, BorderHairline),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column {
                            Text(tr("settings.device_code"), style = MaterialTheme.typography.labelSmall, color = TextSecondary)
                            Text(
                                text = identity.formattedCode.ifBlank { identity.deviceCode.ifBlank { "-" } },
                                fontFamily = FontFamily.Monospace,
                                fontSize = 18.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = TextPrimary
                            )
                        }
                        TextButton(
                            onClick = {
                                val code = identity.formattedCode.ifBlank { identity.deviceCode }
                                viewModel.copyToLocalClipboard(L10n.t("settings.device_code_clip"), code)
                            },
                            enabled = identity.deviceCode.isNotBlank()
                        ) {
                            Icon(Icons.Rounded.ContentCopy, contentDescription = null, modifier = Modifier.size(14.dp))
                            Spacer(Modifier.width(4.dp))
                            Text(tr("btn.copy"), fontSize = 12.sp)
                        }
                    }
                    if (identity.endpointId.isNotBlank()) {
                        HorizontalDivider(thickness = 0.5.dp, color = DividerHairline)
                        Text(
                            text = "Endpoint: ${identity.endpointId}",
                            fontFamily = FontFamily.Monospace,
                            fontSize = 11.sp,
                            color = TextSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    if (identity.coordStatus.isNotBlank()) {
                        Text(
                            text = tr("settings.coord_status", L10n.translateCoreMessage(identity.coordStatus)),
                            fontSize = 11.sp,
                            color = TextSecondary
                        )
                    }
                }
            }

            // Software Version & Auto-Update block
            val updPolicy by viewModel.updater.policy.collectAsState()
            val updChannel by viewModel.updater.channel.collectAsState()
            val updChecking by viewModel.updater.isChecking.collectAsState()
            val updSummary by viewModel.updater.statusSummary.collectAsState()
            val updInfo by viewModel.updater.releaseInfo.collectAsState()
            var policyMenuOpen by remember { mutableStateOf(false) }
            var channelMenuOpen by remember { mutableStateOf(false) }

            Surface(
                color = SurfaceElevated,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(0.5.dp, BorderHairline),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Text(tr("settings.section_update"), style = MaterialTheme.typography.labelSmall, color = TextSecondary)
                                if (AppUpdater.isBeta) {
                                    BetaVersionTag(compact = true)
                                }
                            }
                            Text(
                                text = "${AppUpdater.displayVersion} · $updSummary",
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (updInfo?.hasUpdate == true) Color(0xFFFF9F0A) else TextPrimary
                            )
                        }
                        Button(
                            onClick = { viewModel.updater.checkForUpdates(manual = true) },
                            enabled = !updChecking,
                            shape = RoundedCornerShape(8.dp),
                            colors = ButtonDefaults.buttonColors(containerColor = TextPrimary, contentColor = BgObsidian),
                            contentPadding = PaddingValues(horizontal = 11.dp, vertical = 6.dp)
                        ) {
                            Text(if (updChecking) tr("settings.checking") else tr("settings.check_now"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(tr("settings.update_policy"), fontSize = 12.sp, color = TextSecondary)
                        Box {
                            OutlinedButton(
                                onClick = { policyMenuOpen = true },
                                shape = RoundedCornerShape(8.dp),
                                border = BorderStroke(0.5.dp, BorderHairline),
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                            ) {
                                Text(updPolicy.label, fontSize = 12.sp, color = TextPrimary)
                            }
                            DropdownMenu(
                                expanded = policyMenuOpen,
                                onDismissRequest = { policyMenuOpen = false },
                                containerColor = SurfaceCard
                            ) {
                                UpdateCheckPolicy.entries.forEach { item ->
                                    DropdownMenuItem(
                                        text = { Text(item.label, color = TextPrimary, fontSize = 13.sp) },
                                        onClick = {
                                            viewModel.updater.setPolicy(item)
                                            policyMenuOpen = false
                                        }
                                    )
                                }
                            }
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(tr("settings.update_channel"), fontSize = 12.sp, color = TextSecondary)
                        Box {
                            OutlinedButton(
                                onClick = { channelMenuOpen = true },
                                shape = RoundedCornerShape(8.dp),
                                border = BorderStroke(0.5.dp, BorderHairline),
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                            ) {
                                Text(updChannel.label, fontSize = 12.sp, color = TextPrimary)
                            }
                            DropdownMenu(
                                expanded = channelMenuOpen,
                                onDismissRequest = { channelMenuOpen = false },
                                containerColor = SurfaceCard
                            ) {
                                UpdateChannel.entries.forEach { item ->
                                    DropdownMenuItem(
                                        text = { Text(item.label, color = TextPrimary, fontSize = 13.sp) },
                                        onClick = {
                                            viewModel.updater.setChannel(item)
                                            channelMenuOpen = false
                                        }
                                    )
                                }
                            }
                        }
                    }

                    if (updInfo != null) {
                        TextButton(
                            onClick = {
                                onDismiss()
                                viewModel.updater.setShowUpdateDialog(true)
                            },
                            contentPadding = PaddingValues(0.dp)
                        ) {
                            Text(
                                text = if (updInfo?.hasUpdate == true) tr("settings.view_upgrade") else tr("settings.view_notes"),
                                fontSize = 12.sp,
                                color = if (updInfo?.hasUpdate == true) Color(0xFFFF9F0A) else TextSecondary
                            )
                        }
                    }
                }
            }

            // Default Stream Quality Preset block
            Surface(
                color = SurfaceElevated,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(0.5.dp, BorderHairline),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(tr("settings.default_quality"), style = MaterialTheme.typography.labelSmall, color = TextSecondary)
                    StreamQualitySelector(
                        current = streamQualityPreset,
                        onSelect = viewModel::setStreamQualityPreset,
                        background = BgObsidian,
                        selection = SurfaceElevated,
                        border = BorderHairline,
                        primary = TextPrimary,
                        secondary = TextSecondary
                    )
                    Text(
                        text = streamQualityPreset.detailLabel,
                        fontSize = 11.sp,
                        color = TextSecondary
                    )
                }
            }

            // Default Window Layout & Snug Adaptive Fit Settings
            val winLayoutMode by viewModel.windowLayoutMode.collectAsState()
            val defaultTouchMode by viewModel.touchMode.collectAsState()
            val winDensityPct by viewModel.windowDensityPercent.collectAsState()
            val heightPolicy by viewModel.heightOverflowPolicy.collectAsState()
            val deferRestore by viewModel.deferRestoreUntilDisconnect.collectAsState()
            val followRotate by viewModel.followOrientationResize.collectAsState()
            val gracePreset by viewModel.disconnectGracePreset.collectAsState()
            val excludedApps by viewModel.layoutExcludedBundleIds.collectAsState()

            Surface(
                color = SurfaceElevated,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(0.5.dp, BorderHairline),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text(tr("snug.section_title"), style = MaterialTheme.typography.labelSmall, color = TextSecondary)

                    // Default Window Layout Mode
                    Text(tr("snug.default_layout"), fontSize = 12.sp, color = TextSecondary)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(BgObsidian)
                            .padding(2.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        RemoteWindowLayoutMode.entries.forEach { mode ->
                            val selected = winLayoutMode == mode
                            Surface(
                                onClick = { viewModel.setWindowLayoutMode(mode) },
                                color = if (selected) SurfaceElevated else Color.Transparent,
                                shape = RoundedCornerShape(6.dp),
                                border = if (selected) BorderStroke(0.5.dp, BorderHairline) else null,
                                modifier = Modifier.weight(1f)
                            ) {
                                Box(
                                    modifier = Modifier.padding(vertical = 6.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = mode.label,
                                        fontSize = 12.sp,
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                        color = if (selected) TextPrimary else TextSecondary,
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                    }

                    // Default Touch Gesture Mode
                    Text(tr("settings.default_touch"), fontSize = 12.sp, color = TextSecondary)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(BgObsidian)
                            .padding(2.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        TouchMode.entries.forEach { mode ->
                            val selected = defaultTouchMode == mode
                            Surface(
                                onClick = { viewModel.setTouchMode(mode, persistDefault = true) },
                                color = if (selected) SurfaceElevated else Color.Transparent,
                                shape = RoundedCornerShape(6.dp),
                                border = if (selected) BorderStroke(0.5.dp, BorderHairline) else null,
                                modifier = Modifier.weight(1f)
                            ) {
                                Box(
                                    modifier = Modifier.padding(vertical = 6.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = mode.label,
                                        fontSize = 12.sp,
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                        color = if (selected) TextPrimary else TextSecondary,
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                    }

                    // View Density (75% - 150%)
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(tr("snug.density_label"), fontSize = 12.5.sp, color = TextPrimary)
                            Text(
                                text = L10n.t("snug.density_width_hint", winDensityPct, viewModel.estimatedRemoteLogicalWidthDp()),
                                fontFamily = FontFamily.Monospace,
                                fontSize = 11.sp,
                                color = TextSecondary
                            )
                        }
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            OutlinedButton(
                                onClick = { viewModel.adjustWindowDensity(-5) },
                                enabled = winDensityPct > 75,
                                shape = RoundedCornerShape(7.dp),
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 2.dp)
                            ) { Text("−", color = TextPrimary) }
                            OutlinedButton(
                                onClick = { viewModel.setWindowDensityPercent(100) },
                                shape = RoundedCornerShape(7.dp),
                                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                            ) { Text("$winDensityPct%", fontFamily = FontFamily.Monospace, fontSize = 11.5.sp, color = TextPrimary) }
                            OutlinedButton(
                                onClick = { viewModel.adjustWindowDensity(5) },
                                enabled = winDensityPct < 150,
                                shape = RoundedCornerShape(7.dp),
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 2.dp)
                            ) { Text("+", color = TextPrimary) }
                        }
                    }

                    // Height Overflow Policy
                    Text(tr("snug.height_policy"), fontSize = 12.sp, color = TextSecondary)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(BgObsidian)
                            .padding(2.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        MobileHeightOverflowPolicy.entries.forEach { p ->
                            val selected = heightPolicy == p
                            Surface(
                                onClick = { viewModel.setHeightOverflowPolicy(p) },
                                color = if (selected) SurfaceElevated else Color.Transparent,
                                shape = RoundedCornerShape(6.dp),
                                border = if (selected) BorderStroke(0.5.dp, BorderHairline) else null,
                                modifier = Modifier.weight(1f)
                            ) {
                                Box(
                                    modifier = Modifier.padding(vertical = 6.dp, horizontal = 4.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = p.label,
                                        fontSize = 11.sp,
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                        color = if (selected) TextPrimary else TextSecondary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                        }
                    }

                    // Switch restore & rotation toggles
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(tr("snug.switch_restore"), fontSize = 12.5.sp, color = TextPrimary, modifier = Modifier.weight(1f))
                        Switch(
                            checked = !deferRestore,
                            onCheckedChange = { viewModel.setDeferRestoreUntilDisconnect(!it) }
                        )
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(tr("snug.follow_rotate"), fontSize = 12.5.sp, color = TextPrimary, modifier = Modifier.weight(1f))
                        Switch(
                            checked = followRotate,
                            onCheckedChange = { viewModel.setFollowOrientationResize(it) }
                        )
                    }

                    // Disconnect grace period
                    Text(tr("snug.disconnect_grace"), fontSize = 12.sp, color = TextSecondary)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(BgObsidian)
                            .padding(2.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        MobileDisconnectGracePreset.entries.forEach { preset ->
                            val selected = gracePreset == preset
                            Surface(
                                onClick = { viewModel.setDisconnectGracePreset(preset) },
                                color = if (selected) SurfaceElevated else Color.Transparent,
                                shape = RoundedCornerShape(6.dp),
                                border = if (selected) BorderStroke(0.5.dp, BorderHairline) else null,
                                modifier = Modifier.weight(1f)
                            ) {
                                Box(
                                    modifier = Modifier.padding(vertical = 6.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = preset.label,
                                        fontSize = 11.5.sp,
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                        color = if (selected) TextPrimary else TextSecondary,
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                    }

                    if (excludedApps.isNotEmpty()) {
                        Text(L10n.t("snug.excluded_apps", excludedApps.size), fontSize = 12.sp, color = TextSecondary)
                        excludedApps.forEach { bid ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Text(
                                    text = bid,
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 11.5.sp,
                                    color = TextPrimary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                TextButton(onClick = { viewModel.removeExcludedApp(bid) }) {
                                    Text(tr("btn.revoke"), fontSize = 11.5.sp, color = Color(0xFFFF453A))
                                }
                            }
                        }
                    }
                }
            }

            val tailMode by viewModel.tailscaleMode.collectAsState()
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Tailscale", style = MaterialTheme.typography.labelMedium, color = TextSecondary)
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(tr("tail.enable"), color = TextPrimary, modifier = Modifier.weight(1f))
                    Switch(checked = tailMode != 0, onCheckedChange = { viewModel.setTailscaleMode(if (it) 1 else 0) })
                }
                Text(tr("tail.hint"), style = MaterialTheme.typography.bodySmall, color = TextSecondary)
                if (tailMode != 0) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(tr("tail.only"), color = TextPrimary, modifier = Modifier.weight(1f))
                        Switch(checked = tailMode == 2, onCheckedChange = { viewModel.setTailscaleMode(if (it) 2 else 1) })
                    }
                    Text(tr(if (tailMode == 2) "tail.strict" else "tail.auto"), style = MaterialTheme.typography.bodySmall, color = TextSecondary)
                }
            }

            // WAN Coord & Relay Config
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(tr("settings.section_wan"), style = MaterialTheme.typography.labelMedium, color = TextSecondary)
                OutlinedTextField(
                    value = coordUrl,
                    onValueChange = { coordUrl = it; savedFeedback = false },
                    label = { Text("Coord URL") },
                    singleLine = true,
                    shape = RoundedCornerShape(9.dp),
                    modifier = Modifier.fillMaxWidth(),
                    colors = industrialTextFieldColors()
                )
                OutlinedTextField(
                    value = relayUrl,
                    onValueChange = { relayUrl = it; savedFeedback = false },
                    label = { Text("Relay URL") },
                    singleLine = true,
                    shape = RoundedCornerShape(9.dp),
                    modifier = Modifier.fillMaxWidth(),
                    colors = industrialTextFieldColors()
                )
                OutlinedTextField(
                    value = relayAuthToken,
                    onValueChange = { relayAuthToken = it; savedFeedback = false },
                    label = { Text(tr("settings.relay_token")) },
                    singleLine = true,
                    shape = RoundedCornerShape(9.dp),
                    modifier = Modifier.fillMaxWidth(),
                    colors = industrialTextFieldColors()
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(tr("settings.insecure_tls"), style = MaterialTheme.typography.bodyMedium, color = TextPrimary)
                        Text(tr("settings.insecure_tls_sub"), style = MaterialTheme.typography.bodySmall, color = TextSecondary)
                    }
                    Switch(
                        checked = allowInsecureTls,
                        onCheckedChange = { allowInsecureTls = it; savedFeedback = false }
                    )
                }
                Button(
                    onClick = {
                        viewModel.saveWanConfig(
                            WanConfig(
                                coordUrl = coordUrl.trim(),
                                relayUrl = relayUrl.trim(),
                                relayAuthToken = relayAuthToken.trim(),
                                allowInsecureTls = allowInsecureTls
                            )
                        )
                        savedFeedback = true
                    },
                    shape = RoundedCornerShape(9.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = TextPrimary, contentColor = BgObsidian),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    if (savedFeedback) {
                        Icon(Icons.Rounded.Check, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(5.dp))
                    }
                    Text(if (savedFeedback) tr("settings.saved_wan") else tr("settings.save_wan"), fontWeight = FontWeight.SemiBold)
                }
            }

            // Live Logs
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(tr("settings.live_logs", logs.size), style = MaterialTheme.typography.labelMedium, color = TextSecondary)
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        TextButton(
                            onClick = { viewModel.copyToLocalClipboard(L10n.t("settings.logs_clip"), logs.joinToString("\n")) },
                            enabled = logs.isNotEmpty()
                        ) { Text(tr("btn.copy"), fontSize = 12.sp, color = TextPrimary) }
                        TextButton(
                            onClick = { viewModel.clearLogs() },
                            enabled = logs.isNotEmpty()
                        ) { Text(tr("btn.clear"), fontSize = 12.sp, color = TextSecondary) }
                    }
                }
                Surface(
                    color = BgObsidian,
                    shape = RoundedCornerShape(9.dp),
                    border = BorderStroke(0.5.dp, BorderHairline),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 140.dp, max = 240.dp)
                ) {
                    if (logs.isEmpty()) {
                        Box(modifier = Modifier.padding(12.dp)) {
                            Text(
                                text = tr("settings.no_logs"),
                                fontFamily = FontFamily.Monospace,
                                fontSize = 11.sp,
                                color = TextMuted
                            )
                        }
                    } else {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .verticalScroll(rememberScrollState())
                                .padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(3.dp)
                        ) {
                            logs.asReversed().forEach { line ->
                                Text(
                                    text = line,
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 11.sp,
                                    lineHeight = 15.sp,
                                    color = when {
                                        line.contains("ERROR", ignoreCase = true) ||
                                            line.contains("失败") ||
                                            line.contains("失敗") ||
                                            line.contains("failed", ignoreCase = true) -> StatusDanger
                                        line.contains("connected", ignoreCase = true) ||
                                            line.contains("已就绪") ||
                                            line.contains("已就緒") ||
                                            line.contains("Ready", ignoreCase = true) -> StatusOnline
                                        else -> Color(0xFFD4D4D8)
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SoftwareUpdateDialog(
    updater: AppUpdater,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val info by updater.releaseInfo.collectAsState()
    val isChecking by updater.isChecking.collectAsState()
    val installState by updater.installState.collectAsState()
    val mirrorTest by updater.mirrorTest.collectAsState()
    val hasUpdate = info?.hasUpdate == true

    AlertDialog(
        onDismissRequest = {
            if (!installState.isBusy) onDismiss()
        },
        containerColor = SurfaceCard,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = if (hasUpdate) tr("upd.dlg.found", info?.tagName.orEmpty()) else tr("upd.dlg.latest"),
                        style = MaterialTheme.typography.titleMedium,
                        color = TextPrimary
                    )
                    if (AppUpdater.isBeta) {
                        BetaVersionTag(compact = true)
                    }
                }
                val meta = listOfNotNull(
                    tr("upd.status.current", AppUpdater.displayVersion),
                    if (info?.isPrerelease == true) "[${tr("upd.sheet.beta_badge")}]" else null,
                    info?.formattedDate?.takeIf { it.isNotBlank() },
                    info?.formattedSize?.takeIf { it.isNotBlank() }
                ).joinToString(" · ")
                Text(
                    text = meta,
                    fontFamily = FontFamily.Monospace,
                    fontSize = 11.5.sp,
                    color = TextSecondary
                )
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(tr("upd.dlg.notes_title"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TextSecondary)
                Surface(
                    color = BgObsidian,
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(0.5.dp, BorderHairline),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 120.dp, max = 260.dp)
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        val mdText = info?.releaseNotes?.ifBlank {
                            tr("upd.dlg.no_notes")
                        } ?: tr("upd.dlg.no_notes_short")
                        MarkdownReleaseNotesContent(markdown = mdText)
                    }
                }

                AnimatedVisibility(
                    visible = installState is ApkInstallState.Downloading && mirrorTest.phase != MirrorTestPhase.Idle,
                    enter = fadeIn(tween(220)) + expandVertically(tween(260)),
                    exit = fadeOut(tween(160)) + shrinkVertically(tween(200))
                ) {
                    MirrorSpeedTestPanel(mirrorTest)
                }

                when (val st = installState) {
                    ApkInstallState.Idle -> Unit
                    is ApkInstallState.Downloading -> {
                        val doneMb = st.downloadedBytes / 1048576.0
                        Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                val label = if (st.totalBytes > 0L) {
                                    val totMb = st.totalBytes / 1048576.0
                                    val pct = ((st.downloadedBytes * 100L) / st.totalBytes).coerceIn(0L, 100L)
                                    tr("upd.dlg.dl_progress", doneMb, totMb, pct)
                                } else {
                                    tr("upd.dlg.dl_progress_unknown", doneMb)
                                }
                                Text(label, fontFamily = FontFamily.Monospace, fontSize = 11.5.sp, color = TextPrimary)
                                TextButton(
                                    onClick = { updater.cancelDownload() },
                                    contentPadding = PaddingValues(horizontal = 6.dp, vertical = 2.dp)
                                ) {
                                    Text(tr("btn.cancel"), fontSize = 11.5.sp, color = TextSecondary)
                                }
                            }
                            if (st.totalBytes > 0L) {
                                LinearProgressIndicator(
                                    progress = { (st.downloadedBytes.toFloat() / st.totalBytes.toFloat()).coerceIn(0f, 1f) },
                                    modifier = Modifier.fillMaxWidth()
                                )
                            } else {
                                LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                            }
                        }
                    }
                    is ApkInstallState.ReadyToInstall -> {
                        Text(st.message, fontSize = 12.sp, color = StatusOnline)
                    }
                    is ApkInstallState.Failed -> {
                        Text(st.error, fontSize = 12.sp, color = Color(0xFFFF8A80))
                    }
                }

                if (hasUpdate) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        TextButton(
                            onClick = { updater.skipCurrentAvailableVersion() },
                            enabled = !installState.isBusy
                        ) {
                            Text(tr("upd.dlg.skip"), fontSize = 12.sp, color = TextSecondary)
                        }
                        TextButton(
                            onClick = { updater.openReleaseInBrowser(context) }
                        ) {
                            Text(tr("upd.dlg.browser"), fontSize = 12.sp, color = TextSecondary)
                        }
                    }
                }
            }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                enabled = !installState.isBusy
            ) {
                Text(if (hasUpdate) tr("btn.later") else tr("btn.close"), color = TextSecondary)
            }
        },
        confirmButton = {
            if (hasUpdate) {
                val btnText = when (installState) {
                    is ApkInstallState.Downloading -> tr("upd.dlg.downloading")
                    is ApkInstallState.ReadyToInstall -> tr("upd.dlg.install_now")
                    else -> tr("upd.dlg.download_install")
                }
                Button(
                    onClick = { updater.startDownloadAndInstallApk(context) },
                    enabled = !installState.isBusy,
                    shape = RoundedCornerShape(8.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = TextPrimary, contentColor = BgObsidian)
                ) {
                    Text(btnText, fontWeight = FontWeight.SemiBold)
                }
            } else {
                Button(
                    onClick = { updater.checkForUpdates(manual = true) },
                    enabled = !isChecking,
                    shape = RoundedCornerShape(8.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = TextPrimary, contentColor = BgObsidian)
                ) {
                    Text(if (isChecking) tr("settings.checking") else tr("upd.dlg.recheck"), fontWeight = FontWeight.SemiBold)
                }
            }
        }
    )
}

private val MirrorAmber = Color(0xFFFF9F0A)

/** Pre-download mirror race: headline + latency badge, then one row per mirror. */
@Composable
private fun MirrorSpeedTestPanel(state: MirrorSpeedTestState) {
    val active = state.active
    val name = active?.label.orEmpty()
    val headline = when (state.phase) {
        MirrorTestPhase.Selected -> tr("upd.mirror.selected", name)
        MirrorTestPhase.Untested -> tr("upd.mirror.untested", name)
        MirrorTestPhase.Fallback -> tr("upd.mirror.fallback", name)
        else -> tr("upd.mirror.testing")
    }
    val accent = when (state.phase) {
        MirrorTestPhase.Selected -> StatusOnline
        MirrorTestPhase.Untested, MirrorTestPhase.Fallback -> MirrorAmber
        else -> StatusOffline
    }

    Surface(
        color = BgObsidian,
        shape = RoundedCornerShape(10.dp),
        border = BorderStroke(0.5.dp, BorderHairline),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.padding(10.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                MirrorPulseDot(color = accent, pulsing = state.phase == MirrorTestPhase.Testing)
                Spacer(Modifier.width(8.dp))
                Crossfade(
                    targetState = headline,
                    animationSpec = tween(220),
                    modifier = Modifier.weight(1f),
                    label = "mirrorHeadline"
                ) { text ->
                    Text(
                        text,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = TextPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                AnimatedVisibility(
                    visible = active?.status == MirrorProbeStatus.Measured,
                    enter = fadeIn(tween(200)) + scaleIn(tween(260), initialScale = 0.7f),
                    exit = fadeOut(tween(150))
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            String.format(java.util.Locale.US, "%.1f MB/s", active?.mbps ?: 0.0),
                            fontFamily = FontFamily.Monospace,
                            fontSize = 10.sp,
                            color = TextSecondary
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            tr("upd.mirror.ms", active?.ms ?: 0L),
                            fontFamily = FontFamily.Monospace,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = StatusOnline,
                            modifier = Modifier
                                .background(StatusOnline.copy(alpha = 0.14f), RoundedCornerShape(50))
                                .padding(horizontal = 7.dp, vertical = 1.dp)
                        )
                    }
                }
            }

            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                state.probes.forEach { probe ->
                    MirrorProbeRow(
                        probe = probe,
                        isActive = probe.id == state.activeId,
                        phase = state.phase
                    )
                }
            }
        }
    }
}

@Composable
private fun MirrorPulseDot(color: Color, pulsing: Boolean) {
    val animatedColor by animateColorAsState(color, tween(300), label = "mirrorDotColor")
    val alpha = if (pulsing) {
        val transition = rememberInfiniteTransition(label = "mirrorPulse")
        val a by transition.animateFloat(
            initialValue = 1f,
            targetValue = 0.3f,
            animationSpec = infiniteRepeatable(tween(650), RepeatMode.Reverse),
            label = "mirrorPulseAlpha"
        )
        a
    } else {
        1f
    }
    Box(
        modifier = Modifier
            .size(7.dp)
            .clip(CircleShape)
            .background(animatedColor.copy(alpha = alpha))
    )
}

@Composable
private fun MirrorProbeRow(probe: MirrorProbeState, isActive: Boolean, phase: MirrorTestPhase) {
    val degraded = phase == MirrorTestPhase.Fallback || phase == MirrorTestPhase.Untested
    val isFastest = isActive && phase == MirrorTestPhase.Selected
    val activeColor = if (degraded) MirrorAmber else StatusOnline
    val bg by animateColorAsState(
        if (isActive) SurfaceElevated else Color.Transparent,
        tween(260),
        label = "mirrorRowBg"
    )
    val border by animateColorAsState(
        if (isActive) activeColor.copy(alpha = 0.55f) else BorderHairline,
        tween(260),
        label = "mirrorRowBorder"
    )
    val dotColor = when {
        isActive && probe.status != MirrorProbeStatus.Unreachable && (degraded || probe.status == MirrorProbeStatus.Measured) -> activeColor
        probe.status == MirrorProbeStatus.Unreachable -> StatusDanger
        else -> StatusOffline
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(bg)
            .border(BorderStroke(if (isActive) 1.dp else 0.5.dp, border), RoundedCornerShape(8.dp))
            .padding(horizontal = 10.dp, vertical = 7.dp)
    ) {
        MirrorPulseDot(color = dotColor, pulsing = probe.status == MirrorProbeStatus.Testing)
        Spacer(Modifier.width(8.dp))
        Text(
            probe.label,
            fontSize = 12.sp,
            fontWeight = if (isActive) FontWeight.SemiBold else FontWeight.Normal,
            color = if (probe.status == MirrorProbeStatus.Unreachable) TextMuted else TextPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false)
        )
        AnimatedVisibility(
            visible = isFastest,
            enter = fadeIn(tween(200)) + scaleIn(tween(260), initialScale = 0.5f),
            exit = fadeOut(tween(150))
        ) {
            Text(
                tr("upd.mirror.fastest"),
                fontSize = 9.sp,
                fontWeight = FontWeight.Bold,
                color = BgObsidian,
                modifier = Modifier
                    .padding(start = 6.dp)
                    .background(StatusOnline, RoundedCornerShape(50))
                    .padding(horizontal = 5.dp, vertical = 0.5.dp)
            )
        }
        Spacer(Modifier.weight(1f))
        Crossfade(targetState = probe.status, animationSpec = tween(220), label = "mirrorValue") { status ->
            when (status) {
                MirrorProbeStatus.Testing -> {
                    val transition = rememberInfiniteTransition(label = "mirrorShimmer")
                    val a by transition.animateFloat(
                        initialValue = 0.10f,
                        targetValue = 0.24f,
                        animationSpec = infiniteRepeatable(tween(800), RepeatMode.Reverse),
                        label = "mirrorShimmerAlpha"
                    )
                    Box(
                        modifier = Modifier
                            .size(width = 30.dp, height = 7.dp)
                            .clip(RoundedCornerShape(50))
                            .background(TextPrimary.copy(alpha = a))
                    )
                }
                MirrorProbeStatus.Measured -> Text(
                    tr("upd.mirror.ms", probe.ms),
                    fontFamily = FontFamily.Monospace,
                    fontSize = 11.sp,
                    fontWeight = if (isFastest) FontWeight.SemiBold else FontWeight.Normal,
                    color = if (isFastest) StatusOnline else TextSecondary
                )
                MirrorProbeStatus.Outpaced -> Text(tr("upd.mirror.outpaced"), fontSize = 11.sp, color = TextSecondary)
                MirrorProbeStatus.Unreachable -> Text(tr("upd.mirror.unreachable"), fontSize = 11.sp, color = TextMuted)
            }
        }
    }
}

@Composable
private fun industrialTextFieldColors() = OutlinedTextFieldDefaults.colors(
    focusedContainerColor = SurfaceInput,
    unfocusedContainerColor = SurfaceInput,
    focusedBorderColor = Color(0xFF52525B),
    unfocusedBorderColor = BorderHairline,
    focusedTextColor = TextPrimary,
    unfocusedTextColor = TextPrimary,
    focusedLabelColor = TextSecondary,
    unfocusedLabelColor = TextSecondary,
    cursorColor = TextPrimary
)

private fun formatTargetTextFieldValue(
    input: TextFieldValue,
    previousText: String
): TextFieldValue {
    if (input.composition != null) return input

    var raw = input.text
    var cursor = input.selection.end.coerceIn(0, raw.length)

    if (DeviceBookRepository.isDeviceCodeLike(previousText) &&
        DeviceBookRepository.isDeviceCodeLike(raw) &&
        raw.length == previousText.length - 1 &&
        cursor in 1 until previousText.length &&
        previousText[cursor] == ' '
    ) {
        val prevDigits = previousText.filter { it in '0'..'9' }
        val rawDigits = raw.filter { it in '0'..'9' }
        if (prevDigits == rawDigits) {
            raw = raw.removeRange(cursor - 1, cursor)
            cursor -= 1
        }
    }

    val formatted = DeviceBookRepository.formatTargetInput(raw)
    if (formatted.isEmpty()) return TextFieldValue("", TextRange(0))

    val prefix = raw.substring(0, cursor.coerceAtMost(raw.length))
    val isCode = DeviceBookRepository.isDeviceCodeLike(formatted)
    val countBefore = if (isCode) prefix.count { it in '0'..'9' } else prefix.count { !it.isWhitespace() }
    val newCursor = if (countBefore == 0) {
        0
    } else {
        var seen = 0
        var pos = formatted.length
        for (i in formatted.indices) {
            val match = if (isCode) formatted[i] in '0'..'9' else !formatted[i].isWhitespace()
            if (match && ++seen == countBefore) {
                pos = i + 1
                break
            }
        }
        pos
    }

    return TextFieldValue(formatted, TextRange(newCursor.coerceIn(0, formatted.length)))
}

private sealed interface MdBlock {
    data class Heading(val level: Int, val text: String) : MdBlock
    data object Divider : MdBlock
    data class CodeBlock(val lang: String, val code: String) : MdBlock
    data class Blockquote(val text: String) : MdBlock
    data class Table(val headers: List<String>, val rows: List<List<String>>) : MdBlock
    data class ListItem(val level: Int, val marker: String, val text: String) : MdBlock
    data class Paragraph(val text: String) : MdBlock
}

@Composable
private fun MarkdownReleaseNotesContent(markdown: String) {
    val blocks = remember(markdown) { parseMarkdownBlocks(markdown) }
    blocks.forEach { block ->
        when (block) {
            is MdBlock.Heading -> {
                val sz = when (block.level) {
                    1 -> 15.5.sp
                    2 -> 14.2.sp
                    3 -> 13.2.sp
                    else -> 12.5.sp
                }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        text = buildInlineMarkdown(block.text),
                        fontSize = sz,
                        fontWeight = FontWeight.Bold,
                        color = TextPrimary,
                        lineHeight = 20.sp
                    )
                    if (block.level <= 2) {
                        HorizontalDivider(thickness = 0.5.dp, color = DividerHairline)
                    }
                }
            }
            MdBlock.Divider -> {
                HorizontalDivider(thickness = 0.5.dp, color = DividerHairline)
            }
            is MdBlock.CodeBlock -> {
                Surface(
                    color = SurfaceCard,
                    shape = RoundedCornerShape(7.dp),
                    border = BorderStroke(0.5.dp, BorderHairline),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(
                        text = block.code,
                        fontFamily = FontFamily.Monospace,
                        fontSize = 11.5.sp,
                        lineHeight = 16.5.sp,
                        color = TextPrimary,
                        modifier = Modifier.padding(9.dp)
                    )
                }
            }
            is MdBlock.Blockquote -> {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(7.dp))
                        .background(SurfaceCard)
                        .padding(horizontal = 9.dp, vertical = 6.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .width(3.dp)
                            .height(20.dp)
                            .clip(RoundedCornerShape(1.5.dp))
                            .background(StatusOnline)
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        text = buildInlineMarkdown(block.text),
                        fontSize = 12.sp,
                        lineHeight = 17.sp,
                        color = TextSecondary
                    )
                }
            }
            is MdBlock.Table -> {
                Surface(
                    color = SurfaceCard,
                    shape = RoundedCornerShape(7.dp),
                    border = BorderStroke(0.5.dp, BorderHairline),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(SurfaceElevated)
                                .padding(horizontal = 8.dp, vertical = 5.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            block.headers.forEach { hdr ->
                                Text(
                                    text = buildInlineMarkdown(hdr),
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = TextPrimary,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                        block.rows.forEach { row ->
                            HorizontalDivider(thickness = 0.5.dp, color = DividerHairline)
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 8.dp, vertical = 5.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                block.headers.indices.forEach { col ->
                                    val cell = row.getOrElse(col) { "" }
                                    Text(
                                        text = buildInlineMarkdown(cell),
                                        fontSize = 11.sp,
                                        lineHeight = 15.5.sp,
                                        color = TextPrimary,
                                        modifier = Modifier.weight(1f)
                                    )
                                }
                            }
                        }
                    }
                }
            }
            is MdBlock.ListItem -> {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = (block.level * 12).dp),
                    verticalAlignment = Alignment.Top
                ) {
                    Text(
                        text = block.marker,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = TextSecondary,
                        modifier = Modifier.width(if (block.marker.endsWith(".")) 20.dp else 13.dp)
                    )
                    Text(
                        text = buildInlineMarkdown(block.text),
                        fontSize = 12.5.sp,
                        lineHeight = 18.sp,
                        color = TextPrimary,
                        modifier = Modifier.weight(1f)
                    )
                }
            }
            is MdBlock.Paragraph -> {
                Text(
                    text = buildInlineMarkdown(block.text),
                    fontSize = 12.5.sp,
                    lineHeight = 18.sp,
                    color = TextPrimary
                )
            }
        }
    }
}

private fun buildInlineMarkdown(raw: String): AnnotatedString = buildAnnotatedString {
    var i = 0
    while (i < raw.length) {
        when {
            raw.startsWith("`", i) -> {
                val end = raw.indexOf('`', i + 1)
                if (end > i + 1) {
                    withStyle(
                        SpanStyle(
                            fontFamily = FontFamily.Monospace,
                            fontSize = 11.5.sp,
                            background = SurfaceInput,
                            color = TextPrimary
                        )
                    ) {
                        append(" ${raw.substring(i + 1, end)} ")
                    }
                    i = end + 1
                } else {
                    append(raw[i])
                    i++
                }
            }
            raw.startsWith("**", i) -> {
                val end = raw.indexOf("**", i + 2)
                if (end > i + 2) {
                    withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = TextPrimary)) {
                        append(buildInlineMarkdown(raw.substring(i + 2, end)))
                    }
                    i = end + 2
                } else {
                    append(raw[i])
                    i++
                }
            }
            raw.startsWith("[", i) -> {
                val mid = raw.indexOf("](", i + 1)
                val end = if (mid > i) raw.indexOf(')', mid + 2) else -1
                if (mid > i && end > mid) {
                    withStyle(SpanStyle(fontWeight = FontWeight.Medium, color = StatusOnline)) {
                        append(raw.substring(i + 1, mid))
                    }
                    i = end + 1
                } else {
                    append(raw[i])
                    i++
                }
            }
            raw.startsWith("*", i) && !raw.startsWith("**", i) -> {
                val end = raw.indexOf('*', i + 1)
                if (end > i + 1) {
                    withStyle(SpanStyle(fontStyle = FontStyle.Italic)) {
                        append(raw.substring(i + 1, end))
                    }
                    i = end + 1
                } else {
                    append(raw[i])
                    i++
                }
            }
            else -> {
                append(raw[i])
                i++
            }
        }
    }
}

private fun parseMarkdownBlocks(source: String): List<MdBlock> {
    val lines = source.replace("\r\n", "\n").replace('\r', '\n').split('\n')
    val out = mutableListOf<MdBlock>()
    var i = 0
    while (i < lines.size) {
        val line = lines[i]
        val trimmed = line.trim()
        if (trimmed.isEmpty()) {
            i++
            continue
        }
        if (trimmed.startsWith("```")) {
            val lang = trimmed.removePrefix("```").trim()
            val codeLines = mutableListOf<String>()
            i++
            while (i < lines.size) {
                if (lines[i].trim().startsWith("```")) {
                    i++
                    break
                }
                codeLines.add(lines[i])
                i++
            }
            out.add(MdBlock.CodeBlock(lang, codeLines.joinToString("\n")))
            continue
        }
        if ((trimmed.startsWith("---") || trimmed.startsWith("***") || trimmed.startsWith("___")) &&
            trimmed.all { it == '-' || it == '*' || it == '_' || it == ' ' } &&
            trimmed.count { it != ' ' } >= 3
        ) {
            out.add(MdBlock.Divider)
            i++
            continue
        }
        if (trimmed.startsWith("#")) {
            val hashes = trimmed.takeWhile { it == '#' }
            val rest = trimmed.drop(hashes.length)
            if (hashes.length <= 6 && rest.startsWith(" ")) {
                out.add(MdBlock.Heading(hashes.length.coerceAtMost(4), rest.trim()))
                i++
                continue
            }
        }
        if (trimmed.startsWith("|") && i + 1 < lines.size) {
            val sep = lines[i + 1].trim()
            if (sep.startsWith("|") && sep.contains("-") && sep.all { it in "|:- \t" }) {
                val headers = parseMdTableRow(trimmed)
                val rows = mutableListOf<List<String>>()
                i += 2
                while (i < lines.size && lines[i].trim().startsWith("|")) {
                    rows.add(parseMdTableRow(lines[i].trim()))
                    i++
                }
                if (headers.isNotEmpty()) {
                    out.add(MdBlock.Table(headers, rows))
                    continue
                }
            }
        }
        if (trimmed.startsWith(">")) {
            val quotes = mutableListOf<String>()
            while (i < lines.size && lines[i].trim().startsWith(">")) {
                val q = lines[i].trim().drop(1).trim()
                if (q.isNotEmpty()) quotes.add(q)
                i++
            }
            if (quotes.isNotEmpty()) out.add(MdBlock.Blockquote(quotes.joinToString("\n")))
            continue
        }
        val listItem = parseMdListLine(line)
        if (listItem != null) {
            out.add(listItem)
            i++
            continue
        }
        val paras = mutableListOf(trimmed)
        i++
        while (i < lines.size) {
            val nl = lines[i]
            val nt = nl.trim()
            if (nt.isEmpty() || nt.startsWith("#") || nt.startsWith("```") ||
                nt.startsWith(">") || nt.startsWith("|") || nt.startsWith("---") ||
                parseMdListLine(nl) != null
            ) break
            paras.add(nt)
            i++
        }
        out.add(MdBlock.Paragraph(paras.joinToString(" ")))
    }
    return out
}

private fun parseMdTableRow(row: String): List<String> =
    row.trim().removePrefix("|").removeSuffix("|").split("|").map { it.trim() }

private fun parseMdListLine(rawLine: String): MdBlock.ListItem? {
    var spaces = 0
    for (ch in rawLine) {
        if (ch == ' ') spaces += 1 else if (ch == '\t') spaces += 2 else break
    }
    val level = (spaces / 2).coerceAtMost(3)
    val trimmed = rawLine.trim()
    for (p in listOf("- ", "* ", "+ ")) {
        if (trimmed.startsWith(p)) {
            val bullet = when (level) {
                0 -> "•"
                1 -> "◦"
                else -> "▪"
            }
            return MdBlock.ListItem(level, bullet, trimmed.removePrefix(p))
        }
    }
    val digits = trimmed.takeWhile { it.isDigit() }
    if (digits.isNotEmpty() && trimmed.drop(digits.length).startsWith(". ")) {
        return MdBlock.ListItem(level, "$digits.", trimmed.drop(digits.length + 2))
    }
    return null
}

@Composable
private fun BetaVersionTag(compact: Boolean = false) {
    Surface(
        color = Color(0x28FF9F0A),
        shape = RoundedCornerShape(999.dp),
        border = BorderStroke(0.75.dp, Color(0x78FF9F0A))
    ) {
        Text(
            text = "BETA",
            fontFamily = FontFamily.Monospace,
            fontSize = if (compact) 8.5.sp else 9.5.sp,
            fontWeight = FontWeight.ExtraBold,
            letterSpacing = 0.5.sp,
            color = Color(0xFFFF9F0A),
            modifier = Modifier.padding(
                horizontal = if (compact) 5.dp else 6.dp,
                vertical = if (compact) 1.dp else 2.dp
            )
        )
    }
}
