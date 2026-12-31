package com.tvgo.app

import android.content.Context
import android.os.Bundle
import android.view.KeyEvent
import android.view.ViewGroup
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.annotation.OptIn
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.ui.PlayerView
import coil.compose.AsyncImage
import kotlinx.coroutines.delay
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit
import kotlin.math.abs

private val Cyan = Color(0xFF06B6D4)
private val Violet = Color(0xFF8B5CF6)
private val Coral = Color(0xFFF43F5E)
private val Amber = Color(0xFFF59E0B)
private val Emerald = Color(0xFF10B981)

private val PrismBrush = Brush.linearGradient(listOf(Cyan, Violet, Coral, Amber))

private val AvatarGradients = listOf(
    Brush.linearGradient(listOf(Cyan, Color(0xFF3B82F6))),
    Brush.linearGradient(listOf(Violet, Color(0xFFEC4899))),
    Brush.linearGradient(listOf(Coral, Amber)),
    Brush.linearGradient(listOf(Emerald, Cyan)),
    Brush.linearGradient(listOf(Color(0xFF6366F1), Violet)),
)

enum class LibraryFilter { ALL, FAVORITES, RECENT, COUNTRY }

class MainActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            TvGoRootApp()
        }
    }
}

@Composable
fun TvGoRootApp() {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("tvgo_prefs", Context.MODE_PRIVATE) }

    val catalog = remember { CatalogLoader.loadFromAssets(context) }
    val countryMap = remember(catalog) { catalog.countries.associateBy { it.code } }

    val adShield = remember { AdShieldInterceptor() }
    var adShieldEnabled by remember { mutableStateOf(true) }
    var blockedCount by remember { mutableIntStateOf(0) }

    val systemDark = isSystemInDarkTheme()
    var darkMode by remember {
        mutableStateOf(
            if (prefs.contains("dark_mode")) prefs.getBoolean("dark_mode", true) else systemDark
        )
    }

    var favorites by remember {
        mutableStateOf(prefs.getStringSet("favorites", emptySet())?.toSet() ?: emptySet())
    }
    var recentIds by remember {
        mutableStateOf(
            prefs.getString("recent", "")?.split(",")?.filter { it.isNotEmpty() } ?: emptyList()
        )
    }

    var filterMode by remember { mutableStateOf(LibraryFilter.ALL) }
    var selectedCountryCode by remember { mutableStateOf("ALL") }
    var selectedCategory by remember { mutableStateOf("ALL") }
    var searchQuery by remember { mutableStateOf("") }
    var countrySearch by remember { mutableStateOf("") }
    var showSearchDialog by remember { mutableStateOf(false) }
    var showCountryFilterDialog by remember { mutableStateOf(false) }

    var activeChannel by remember { mutableStateOf<Channel?>(null) }

    // Periodically sync Ad Shield counter into UI
    LaunchedEffect(Unit) {
        while (true) {
            blockedCount = adShield.totalBlocked()
            delay(1000)
        }
    }

    fun toggleFavorite(id: String) {
        val next = favorites.toMutableSet()
        if (!next.add(id)) next.remove(id)
        favorites = next
        prefs.edit().putStringSet("favorites", next).apply()
    }

    fun recordRecent(id: String) {
        val next = (listOf(id) + recentIds.filter { it != id }).take(40)
        recentIds = next
        prefs.edit().putString("recent", next.joinToString(",")).apply()
    }

    fun playChannel(ch: Channel) {
        activeChannel = ch
        recordRecent(ch.id)
    }

    val baseChannels = remember(catalog, filterMode, selectedCountryCode, favorites, recentIds) {
        when (filterMode) {
            LibraryFilter.ALL -> catalog.channels
            LibraryFilter.FAVORITES -> catalog.channels.filter { it.id in favorites }
            LibraryFilter.RECENT -> {
                val order = recentIds.withIndex().associate { it.value to it.index }
                catalog.channels.filter { it.id in order }.sortedBy { order[it.id] ?: Int.MAX_VALUE }
            }
            LibraryFilter.COUNTRY -> catalog.channels.filter { it.country == selectedCountryCode }
        }
    }

    val categories = remember(baseChannels) {
        baseChannels.groupingBy { it.group }.eachCount()
            .entries.sortedByDescending { it.value }
            .take(12)
            .map { it.key to it.value }
    }

    val filteredChannels = remember(baseChannels, selectedCategory, searchQuery, countryMap) {
        var list = baseChannels
        if (selectedCategory != "ALL") {
            list = list.filter { it.group == selectedCategory }
        }
        val q = searchQuery.trim().lowercase()
        if (q.isNotEmpty()) {
            list = list.filter { ch ->
                val cm = countryMap[ch.country]
                ch.name.lowercase().contains(q) ||
                    ch.group.lowercase().contains(q) ||
                    ch.country.lowercase().contains(q) ||
                    (cm?.name?.lowercase()?.contains(q) == true) ||
                    ch.language.lowercase().contains(q)
            }
        }
        list
    }

    val filteredCountries = remember(catalog, countrySearch) {
        val q = countrySearch.trim().lowercase()
        if (q.isEmpty()) catalog.countries
        else catalog.countries.filter {
            it.name.lowercase().contains(q) || it.code.lowercase().contains(q)
        }
    }

    val bg = if (darkMode) Color(0xFF070A13) else Color(0xFFF2F6FC)
    val surface = if (darkMode) Color(0xFF11172A) else Color.White
    val surfaceSoft = if (darkMode) Color(0xFF182038) else Color(0xFFE7EEF9)
    val textPrimary = if (darkMode) Color(0xFFF8FAFC) else Color(0xFF0F172A)
    val textSecondary = if (darkMode) Color(0xFF94A3B8) else Color(0xFF475569)
    val borderCol = if (darkMode) Color.White.copy(alpha = 0.11f) else Color(0xFF0F172A).copy(alpha = 0.10f)

    MaterialTheme(
        colorScheme = if (darkMode) darkColorScheme(background = bg, surface = surface)
        else lightColorScheme(background = bg, surface = surface)
    ) {
        Box(modifier = Modifier.fillMaxSize().background(bg)) {
            if (activeChannel != null) {
                val ch = activeChannel!!
                PlayerOverlayScreen(
                    channel = ch,
                    countryMeta = countryMap[ch.country],
                    adShield = adShield,
                    adShieldEnabled = adShieldEnabled,
                    blockedCount = blockedCount,
                    isFavorite = ch.id in favorites,
                    onToggleFavorite = { toggleFavorite(ch.id) },
                    onStepChannel = { delta ->
                        if (filteredChannels.isNotEmpty()) {
                            val idx = filteredChannels.indexOfFirst { it.id == ch.id }
                            val nextIdx = if (idx == -1) 0 else (idx + delta + filteredChannels.size) % filteredChannels.size
                            playChannel(filteredChannels[nextIdx])
                        }
                    },
                    onBack = { activeChannel = null }
                )
            } else {
                Column(modifier = Modifier.fillMaxSize()) {
                    // Top Bar
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(surface.copy(alpha = 0.92f))
                            .border(1.dp, borderCol)
                            .padding(horizontal = 20.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(38.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .background(PrismBrush),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(Icons.Default.PlayArrow, contentDescription = null, tint = Color.White)
                        }

                        Column {
                            Text(
                                text = "TvGo",
                                fontSize = 20.sp,
                                fontWeight = FontWeight.ExtraBold,
                                color = textPrimary
                            )
                            Text(
                                text = "${catalog.channels.size} live channels · ${catalog.countries.size} countries",
                                fontSize = 12.sp,
                                color = textSecondary
                            )
                        }

                        Spacer(Modifier.weight(1f))

                        // Search Button (opens dialog on click so D-pad never gets trapped)
                        TvFocusableChip(
                            selected = searchQuery.isNotEmpty(),
                            accentColor = Cyan,
                            surfaceColor = surfaceSoft,
                            textColor = textPrimary,
                            onClick = { showSearchDialog = true }
                        ) {
                            Icon(Icons.Default.Search, contentDescription = "Search", tint = Cyan, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = if (searchQuery.isEmpty()) "Search channels…" else "Search: $searchQuery",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }

                        // Ad Shield Pill
                        TvFocusableChip(
                            selected = adShieldEnabled,
                            accentColor = if (adShieldEnabled) Emerald else Amber,
                            surfaceColor = surfaceSoft,
                            textColor = if (adShieldEnabled) Emerald else Amber,
                            onClick = {
                                adShieldEnabled = !adShieldEnabled
                                adShield.enabled.set(adShieldEnabled)
                            }
                        ) {
                            Icon(Icons.Default.Shield, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = if (adShieldEnabled) "Ad Shield · $blockedCount" else "Shield Paused",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }

                        // Theme Toggle
                        TvFocusableChip(
                            selected = false,
                            accentColor = Violet,
                            surfaceColor = surfaceSoft,
                            textColor = textPrimary,
                            onClick = {
                                darkMode = !darkMode
                                prefs.edit().putBoolean("dark_mode", darkMode).apply()
                            }
                        ) {
                            Icon(
                                if (darkMode) Icons.Default.LightMode else Icons.Default.DarkMode,
                                contentDescription = "Toggle theme",
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(if (darkMode) "Light" else "Dark", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }

                    // Body: Left Country Rail + Right Category & Channel Grid
                    Row(modifier = Modifier.fillMaxSize()) {
                        // Country Rail
                        LazyColumn(
                            modifier = Modifier
                                .width(245.dp)
                                .fillMaxHeight()
                                .background(surface.copy(alpha = 0.65f))
                                .border(1.dp, borderCol)
                                .padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            item {
                                Text(
                                    "LIBRARY",
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = textSecondary,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)
                                )
                            }
                            item {
                                SidebarItemRow(
                                    label = "🌍  All Countries",
                                    count = catalog.channels.size,
                                    selected = filterMode == LibraryFilter.ALL,
                                    surfaceColor = surfaceSoft,
                                    textColor = textPrimary,
                                    onClick = {
                                        filterMode = LibraryFilter.ALL
                                        selectedCountryCode = "ALL"
                                        selectedCategory = "ALL"
                                    }
                                )
                            }
                            item {
                                SidebarItemRow(
                                    label = "⭐  Favorites",
                                    count = favorites.size,
                                    selected = filterMode == LibraryFilter.FAVORITES,
                                    surfaceColor = surfaceSoft,
                                    textColor = textPrimary,
                                    onClick = {
                                        filterMode = LibraryFilter.FAVORITES
                                        selectedCategory = "ALL"
                                    }
                                )
                            }
                            item {
                                SidebarItemRow(
                                    label = "🕒  Recently Watched",
                                    count = recentIds.size,
                                    selected = filterMode == LibraryFilter.RECENT,
                                    surfaceColor = surfaceSoft,
                                    textColor = textPrimary,
                                    onClick = {
                                        filterMode = LibraryFilter.RECENT
                                        selectedCategory = "ALL"
                                    }
                                )
                            }

                            item {
                                Spacer(Modifier.height(8.dp))
                                Text(
                                    "COUNTRIES (${catalog.countries.size})",
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = textSecondary,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)
                                )
                            }

                            item {
                                SidebarItemRow(
                                    label = if (countrySearch.isEmpty()) "🔍  Filter countries…" else "🔍  Filter: $countrySearch",
                                    count = filteredCountries.size,
                                    selected = countrySearch.isNotEmpty(),
                                    surfaceColor = surfaceSoft,
                                    textColor = textPrimary,
                                    onClick = { showCountryFilterDialog = true }
                                )
                            }

                            items(filteredCountries, key = { it.code }) { c ->
                                SidebarItemRow(
                                    label = "${c.flag}  ${c.name}",
                                    count = c.count,
                                    selected = filterMode == LibraryFilter.COUNTRY && selectedCountryCode == c.code,
                                    surfaceColor = surfaceSoft,
                                    textColor = textPrimary,
                                    onClick = {
                                        filterMode = LibraryFilter.COUNTRY
                                        selectedCountryCode = c.code
                                        selectedCategory = "ALL"
                                    }
                                )
                            }
                        }

                        // Main Content Area
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .padding(16.dp)
                        ) {
                            // Category Row
                            LazyRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.fillMaxWidth().padding(bottom = 12.dp)
                            ) {
                                item {
                                    TvFocusableChip(
                                        selected = selectedCategory == "ALL",
                                        accentColor = Cyan,
                                        surfaceColor = surfaceSoft,
                                        textColor = textPrimary,
                                        onClick = { selectedCategory = "ALL" }
                                    ) {
                                        Text("All Categories", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                    }
                                }
                                items(categories, key = { it.first }) { (cat, cnt) ->
                                    TvFocusableChip(
                                        selected = selectedCategory == cat,
                                        accentColor = Cyan,
                                        surfaceColor = surfaceSoft,
                                        textColor = textPrimary,
                                        onClick = { selectedCategory = cat }
                                    ) {
                                        Text("$cat ($cnt)", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                    }
                                }
                            }

                            val headerTitle = when (filterMode) {
                                LibraryFilter.ALL -> "All Verified Channels (${filteredChannels.size})"
                                LibraryFilter.FAVORITES -> "Favorites (${filteredChannels.size})"
                                LibraryFilter.RECENT -> "Recently Watched (${filteredChannels.size})"
                                LibraryFilter.COUNTRY -> {
                                    val cm = countryMap[selectedCountryCode]
                                    "${cm?.flag ?: "🌍"} ${cm?.name ?: selectedCountryCode} (${filteredChannels.size})"
                                }
                            }
                            Text(
                                text = headerTitle,
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Bold,
                                color = textPrimary,
                                modifier = Modifier.padding(bottom = 12.dp)
                            )

                            if (filteredChannels.isEmpty()) {
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Text("No matching channels found.", color = textSecondary, fontSize = 15.sp)
                                }
                            } else {
                                LazyVerticalGrid(
                                    columns = GridCells.Adaptive(minSize = 195.dp),
                                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                                    verticalArrangement = Arrangement.spacedBy(12.dp),
                                    modifier = Modifier.fillMaxSize()
                                ) {
                                    items(filteredChannels, key = { it.id }) { ch ->
                                        ChannelCard(
                                            channel = ch,
                                            country = countryMap[ch.country],
                                            isFavorite = ch.id in favorites,
                                            surfaceColor = surface,
                                            softColor = surfaceSoft,
                                            textPrimary = textPrimary,
                                            textSecondary = textSecondary,
                                            borderColor = borderCol,
                                            onPlay = { playChannel(ch) },
                                            onToggleFav = { toggleFavorite(ch.id) }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if (showSearchDialog) {
                FilterInputDialog(
                    title = "Search Channels",
                    placeholder = "Channel, country, or category…",
                    initialValue = searchQuery,
                    onApply = { searchQuery = it; showSearchDialog = false },
                    onClear = { searchQuery = ""; showSearchDialog = false },
                    onDismiss = { showSearchDialog = false }
                )
            }

            if (showCountryFilterDialog) {
                FilterInputDialog(
                    title = "Filter Countries",
                    placeholder = "Type country name or code…",
                    initialValue = countrySearch,
                    onApply = { countrySearch = it; showCountryFilterDialog = false },
                    onClear = { countrySearch = ""; showCountryFilterDialog = false },
                    onDismiss = { showCountryFilterDialog = false }
                )
            }
        }
    }
}

@Composable
fun FilterInputDialog(
    title: String,
    placeholder: String,
    initialValue: String,
    onApply: (String) -> Unit,
    onClear: () -> Unit,
    onDismiss: () -> Unit
) {
    var draft by remember(initialValue) { mutableStateOf(initialValue) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title, fontWeight = FontWeight.Bold) },
        text = {
            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it },
                singleLine = true,
                placeholder = { Text(placeholder) },
                modifier = Modifier.fillMaxWidth()
            )
        },
        confirmButton = {
            Button(onClick = { onApply(draft) }) {
                Text("Apply")
            }
        },
        dismissButton = {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = onClear) { Text("Clear") }
                TextButton(onClick = onDismiss) { Text("Cancel") }
            }
        }
    )
}

@Composable
fun SidebarItemRow(
    label: String,
    count: Int,
    selected: Boolean,
    surfaceColor: Color,
    textColor: Color,
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val bgBrush = when {
        selected -> Brush.horizontalGradient(listOf(Cyan, Violet))
        focused -> SolidColor(surfaceColor)
        else -> SolidColor(Color.Transparent)
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(bgBrush)
            .border(
                width = if (focused) 2.dp else 0.dp,
                color = if (focused) Cyan else Color.Transparent,
                shape = RoundedCornerShape(10.dp)
            )
            .onFocusChanged { focused = it.isFocused }
            .clickable { onClick() }
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = label,
            color = if (selected) Color.White else textColor,
            fontSize = 13.sp,
            fontWeight = if (selected || focused) FontWeight.Bold else FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        Spacer(Modifier.width(6.dp))
        Text(
            text = "$count",
            color = if (selected) Color.White.copy(alpha = 0.9f) else textColor.copy(alpha = 0.65f),
            fontSize = 11.sp,
            fontWeight = FontWeight.Bold
        )
    }
}

@Composable
fun TvFocusableChip(
    selected: Boolean,
    accentColor: Color,
    surfaceColor: Color,
    textColor: Color,
    onClick: () -> Unit,
    content: @Composable RowScope.() -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    Row(
        modifier = Modifier
            .scale(if (focused) 1.04f else 1f)
            .clip(RoundedCornerShape(50))
            .background(if (selected) accentColor.copy(alpha = 0.18f) else surfaceColor)
            .border(
                width = if (focused || selected) 1.5.dp else 1.dp,
                color = when {
                    focused -> Cyan
                    selected -> accentColor
                    else -> Color.Transparent
                },
                shape = RoundedCornerShape(50)
            )
            .onFocusChanged { focused = it.isFocused }
            .clickable { onClick() }
            .padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content
    )
}

@Composable
fun ChannelCard(
    channel: Channel,
    country: CountryMeta?,
    isFavorite: Boolean,
    surfaceColor: Color,
    softColor: Color,
    textPrimary: Color,
    textSecondary: Color,
    borderColor: Color,
    onPlay: () -> Unit,
    onToggleFav: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val grad = AvatarGradients[abs(channel.name.hashCode()) % AvatarGradients.size]

    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .scale(if (focused) 1.03f else 1f)
            .onFocusChanged { focused = it.isFocused }
            .clickable { onPlay() },
        shape = RoundedCornerShape(14.dp),
        color = surfaceColor,
        border = BorderStroke(
            width = if (focused) 2.5.dp else 1.dp,
            brush = if (focused) PrismBrush else SolidColor(borderColor)
        ),
        shadowElevation = if (focused) 10.dp else 2.dp
    ) {
        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .size(46.dp)
                        .clip(RoundedCornerShape(11.dp))
                        .background(softColor),
                    contentAlignment = Alignment.Center
                ) {
                    var logoFailed by remember(channel.logo) { mutableStateOf(channel.logo.isEmpty()) }
                    if (!logoFailed) {
                        AsyncImage(
                            model = channel.logo,
                            contentDescription = channel.name,
                            contentScale = ContentScale.Fit,
                            onError = { logoFailed = true },
                            modifier = Modifier.fillMaxSize().padding(4.dp)
                        )
                    } else {
                        Box(
                            modifier = Modifier.fillMaxSize().background(grad),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(channel.initials, color = Color.White, fontWeight = FontWeight.ExtraBold, fontSize = 15.sp)
                        }
                    }
                }

                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(country?.flag ?: "🌍", fontSize = 18.sp)
                    IconButton(onClick = onToggleFav, modifier = Modifier.size(28.dp)) {
                        Icon(
                            if (isFavorite) Icons.Default.Star else Icons.Default.StarOutline,
                            contentDescription = "Favorite",
                            tint = if (isFavorite) Amber else textSecondary,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }

            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    text = channel.name,
                    color = textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = channel.group,
                        color = textSecondary,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(Emerald))
                        Text("LIVE", color = Emerald, fontSize = 10.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }
}

@OptIn(UnstableApi::class)
@Composable
fun PlayerOverlayScreen(
    channel: Channel,
    countryMeta: CountryMeta?,
    adShield: AdShieldInterceptor,
    adShieldEnabled: Boolean,
    blockedCount: Int,
    isFavorite: Boolean,
    onToggleFavorite: () -> Unit,
    onStepChannel: (Int) -> Unit,
    onBack: () -> Unit
) {
    val context = LocalContext.current
    var showOsd by remember { mutableStateOf(true) }
    var isBuffering by remember { mutableStateOf(true) }
    var errorMsg by remember { mutableStateOf<String?>(null) }
    var bypassShieldOnce by remember(channel.id) { mutableStateOf(false) }

    val okHttpClient = remember {
        OkHttpClient.Builder()
            .addInterceptor(adShield)
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .build()
    }

    val exoPlayer = remember {
        val dsFactory = OkHttpDataSource.Factory(okHttpClient)
            .setUserAgent("TvGo-AndroidTV/1.0")
        ExoPlayer.Builder(context)
            .setMediaSourceFactory(HlsMediaSource.Factory(dsFactory))
            .build()
    }

    DisposableEffect(Unit) {
        onDispose { exoPlayer.release() }
    }

    LaunchedEffect(channel.id, bypassShieldOnce) {
        isBuffering = true
        errorMsg = null
        showOsd = true
        adShield.enabled.set(adShieldEnabled && !bypassShieldOnce)

        exoPlayer.setMediaItem(MediaItem.fromUri(channel.url))
        exoPlayer.prepare()
        exoPlayer.playWhenReady = true
    }

    DisposableEffect(exoPlayer, channel.id) {
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                isBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_READY) {
                    errorMsg = null
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                if (!bypassShieldOnce && adShieldEnabled) {
                    bypassShieldOnce = true
                } else {
                    isBuffering = false
                    errorMsg = error.localizedMessage ?: "Stream temporarily unavailable"
                }
            }
        }
        exoPlayer.addListener(listener)
        onDispose { exoPlayer.removeListener(listener) }
    }

    LaunchedEffect(showOsd, channel.id) {
        if (showOsd) {
            delay(5000)
            showOsd = false
        }
    }

    BackHandler { onBack() }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .onPreviewKeyEvent { evt ->
                if (evt.nativeKeyEvent.action == KeyEvent.ACTION_DOWN) {
                    when (evt.nativeKeyEvent.keyCode) {
                        KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_MEDIA_NEXT -> {
                            onStepChannel(1); true
                        }
                        KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                            onStepChannel(-1); true
                        }
                        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_INFO -> {
                            showOsd = !showOsd; true
                        }
                        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                            if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                            showOsd = true; true
                        }
                        else -> false
                    }
                } else false
            }
            .clickable { showOsd = !showOsd }
    ) {
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    player = exoPlayer
                    useController = false
                    keepScreenOn = true
                    layoutParams = ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                }
            },
            modifier = Modifier.fillMaxSize()
        )

        if (isBuffering) {
            CircularProgressIndicator(
                color = Cyan,
                modifier = Modifier.align(Alignment.Center)
            )
        }

        if (errorMsg != null) {
            Column(
                modifier = Modifier
                    .align(Alignment.Center)
                    .clip(RoundedCornerShape(16.dp))
                    .background(Color(0xDD0B1021))
                    .padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text(errorMsg!!, color = Color.White, fontWeight = FontWeight.SemiBold)
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Button(onClick = { onStepChannel(1) }) { Text("Next Channel") }
                    OutlinedButton(onClick = onBack) { Text("Back", color = Color.White) }
                }
            }
        }

        AnimatedVisibility(
            visible = showOsd,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.BottomCenter)
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(
                        Brush.verticalGradient(listOf(Color.Transparent, Color(0xE6070A13)))
                    )
                    .padding(horizontal = 28.dp, vertical = 22.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                IconButton(onClick = onBack) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back", tint = Color.White)
                }

                Column(modifier = Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(channel.name, color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                        Box(
                            modifier = Modifier.clip(RoundedCornerShape(50)).background(Coral.copy(alpha = 0.25f)).padding(horizontal = 8.dp, vertical = 2.dp)
                        ) {
                            Text("LIVE", color = Coral, fontSize = 11.sp, fontWeight = FontWeight.ExtraBold)
                        }
                        Box(
                            modifier = Modifier.clip(RoundedCornerShape(50)).background(Emerald.copy(alpha = 0.22f)).padding(horizontal = 8.dp, vertical = 2.dp)
                        ) {
                            Text("Ad-Free · $blockedCount", color = Emerald, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                    Text(
                        "${countryMeta?.flag ?: "🌍"} ${countryMeta?.name ?: channel.country} · ${channel.group}  ·  Press ▲/▼ to zap channels",
                        color = Color.White.copy(alpha = 0.78f),
                        fontSize = 13.sp
                    )
                }

                IconButton(onClick = { onStepChannel(-1) }) {
                    Icon(Icons.Default.SkipPrevious, contentDescription = "Previous", tint = Color.White)
                }
                IconButton(onClick = { onStepChannel(1) }) {
                    Icon(Icons.Default.SkipNext, contentDescription = "Next", tint = Color.White)
                }
                IconButton(onClick = onToggleFavorite) {
                    Icon(
                        if (isFavorite) Icons.Default.Star else Icons.Default.StarOutline,
                        contentDescription = "Favorite",
                        tint = if (isFavorite) Amber else Color.White
                    )
                }
            }
        }
    }
}
