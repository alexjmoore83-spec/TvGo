/* ==========================================================================
   TvGo Web App — Country-Separated Ad-Free Global Live TV
   ========================================================================== */

(function () {
  'use strict';

  const AD_DOMAIN_PATTERNS = [
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'imasdk.googleapis.com',
    'pagead2.googlesyndication.com',
    'springserve.com',
    'spotxchange.com',
    'spotx.tv',
    'fwmrm.net',
    'freewheel.tv',
    'innovid.com',
    'moatads.com',
    'scorecardresearch.com',
    'chartbeat.com',
    'adnxs.com',
    'pubmatic.com',
    'rubiconproject.com',
    'openx.net',
    'criteo.com',
    'taboola.com',
    'outbrain.com',
    'adsrvr.org',
    'demdex.net',
    'omtrdc.net',
    'conviva.com',
    'youbora',
    'amazon-adsystem.com',
    'adsystem.com',
  ];

  const AD_SEGMENT_PATTERNS = [
    /\/ads?\//i,
    /\/adserver/i,
    /\/ad-?break/i,
    /\/preroll/i,
    /\/midroll/i,
    /\/postroll/i,
    /\/bumper/i,
    /\/ssai[-_/]?ad/i,
    /\/dai[-_/]?ad/i,
    /\/vast/i,
    /\/vmap/i,
    /doubleclick/i,
    /googlesyndication/i,
    /springserve/i,
    /freewheel/i,
    /spotx/i,
    /innovid/i,
    /creative[_-]?ad/i,
  ];

  const AVATAR_GRADIENTS = [
    'linear-gradient(135deg, #06B6D4, #3B82F6)',
    'linear-gradient(135deg, #8B5CF6, #EC4899)',
    'linear-gradient(135deg, #F43F5E, #F59E0B)',
    'linear-gradient(135deg, #10B981, #06B6D4)',
    'linear-gradient(135deg, #6366F1, #8B5CF6)',
    'linear-gradient(135deg, #EC4899, #F43F5E)',
  ];

  const state = {
    allChannels: [],
    webChannels: [],
    countries: [],
    corsOnly: false,
    selectedCountry: 'ALL',
    selectedCategory: 'ALL',
    activeView: 'all', // 'all' | 'favorites' | 'recent'
    searchQuery: '',
    currentChannel: null,
    hls: null,
    playToken: 0,
    statusTimer: null,
    favorites: new Set(),
    recent: [],
    pageLimit: 60,
    adShieldEnabled: true,
    adStats: { ssai: 0, pods: 0, trackers: 0 },
  };

  // DOM Elements
  const el = {
    statsBadge: document.getElementById('statsBadge'),
    searchInput: document.getElementById('searchInput'),
    searchKbd: document.getElementById('searchKbd'),
    adShieldBtn: document.getElementById('adShieldBtn'),
    adShieldPopover: document.getElementById('adShieldPopover'),
    adShieldToggle: document.getElementById('adShieldToggle'),
    adBlockedCount: document.getElementById('adBlockedCount'),
    statSsai: document.getElementById('statSsai'),
    statPods: document.getElementById('statPods'),
    statTrackers: document.getElementById('statTrackers'),
    playerStage: document.getElementById('playerStage'),
    videoFrame: document.getElementById('videoFrame'),
    video: document.getElementById('videoPlayer'),
    idleHero: document.getElementById('idleHero'),
    playerStatus: document.getElementById('playerStatus'),
    playerStatusText: document.getElementById('playerStatusText'),
    npLogo: document.getElementById('npLogo'),
    npInitials: document.getElementById('npInitials'),
    npTitle: document.getElementById('npTitle'),
    npSub: document.getElementById('npSub'),
    npLiveChip: document.getElementById('npLiveChip'),
    npShieldChip: document.getElementById('npShieldChip'),
    qualityWrap: document.getElementById('qualityWrap'),
    qualitySelect: document.getElementById('qualitySelect'),
    prevChBtn: document.getElementById('prevChBtn'),
    nextChBtn: document.getElementById('nextChBtn'),
    favCurrentBtn: document.getElementById('favCurrentBtn'),
    pipBtn: document.getElementById('pipBtn'),
    theaterBtn: document.getElementById('theaterBtn'),
    fullscreenBtn: document.getElementById('fullscreenBtn'),
    countryStrip: document.getElementById('countryStrip'),
    countrySummary: document.getElementById('countrySummary'),
    categoryStrip: document.getElementById('categoryStrip'),
    channelGrid: document.getElementById('channelGrid'),
    resultsCount: document.getElementById('resultsCount'),
    corsOnlyToggle: document.getElementById('corsOnlyToggle'),
    emptyState: document.getElementById('emptyState'),
    loadMoreWrap: document.getElementById('loadMoreWrap'),
    loadMoreBtn: document.getElementById('loadMoreBtn'),
    favCountBadge: document.getElementById('favCountBadge'),
    countriesModal: document.getElementById('countriesModal'),
    countriesModalGrid: document.getElementById('countriesModalGrid'),
    countrySearchInput: document.getElementById('countrySearchInput'),
    closeCountriesModal: document.getElementById('closeCountriesModal'),
    allCountriesModalBtn: document.getElementById('allCountriesModalBtn'),
    openCountriesBtn: document.getElementById('openCountriesBtn'),
    surpriseMeBtn: document.getElementById('surpriseMeBtn'),
    resetFiltersBtn: document.getElementById('resetFiltersBtn'),
    metaThemeColor: document.getElementById('metaThemeColor'),
  };

  /* ------------------------------------------------------------------------
     Ad Shield Engine (Network Interceptor + HLS Manifest Ad Stripper)
     ------------------------------------------------------------------------ */

  function isAdUrl(urlStr) {
    if (!urlStr || typeof urlStr !== 'string') return false;
    const lower = urlStr.toLowerCase();
    return AD_DOMAIN_PATTERNS.some((domain) => lower.includes(domain));
  }

  function recordAdBlock(kind, amount) {
    if (!amount) return;
    state.adStats[kind] += amount;
    updateAdShieldUI();
  }

  function updateAdShieldUI() {
    const total = state.adStats.ssai + state.adStats.pods + state.adStats.trackers;
    el.adBlockedCount.textContent = total;
    el.statSsai.textContent = state.adStats.ssai;
    el.statPods.textContent = state.adStats.pods;
    el.statTrackers.textContent = state.adStats.trackers;
    el.adShieldBtn.classList.toggle('active', state.adShieldEnabled);
    el.adShieldBtn.classList.toggle('paused', !state.adShieldEnabled);
    if (el.npShieldChip) {
      el.npShieldChip.textContent = state.adShieldEnabled ? 'Ad-Free' : 'Shield Paused';
    }
  }

  function installNetworkAdBlocker() {
    const origFetch = window.fetch ? window.fetch.bind(window) : null;
    if (origFetch) {
      window.fetch = function (input, init) {
        const url = typeof input === 'string' ? input : (input && input.url) || '';
        if (state.adShieldEnabled && isAdUrl(url)) {
          recordAdBlock('trackers', 1);
          return Promise.resolve(new Response('', { status: 204, statusText: 'Blocked by TvGo Ad Shield' }));
        }
        return origFetch(input, init);
      };
    }

    const origOpen = XMLHttpRequest.prototype.open;
    const origSend = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.open = function (method, url) {
      this._tvgoUrl = typeof url === 'string' ? url : String(url || '');
      return origOpen.apply(this, arguments);
    };
    XMLHttpRequest.prototype.send = function () {
      if (state.adShieldEnabled && isAdUrl(this._tvgoUrl)) {
        recordAdBlock('trackers', 1);
        try {
          Object.defineProperty(this, 'status', { value: 204 });
          Object.defineProperty(this, 'readyState', { value: 4 });
        } catch (e) {}
        if (typeof this.onload === 'function') this.onload();
        return;
      }
      return origSend.apply(this, arguments);
    };
  }

  function stripHlsAds(manifestText) {
    if (!state.adShieldEnabled || typeof manifestText !== 'string') return manifestText;
    if (!manifestText.includes('#EXTM3U')) return manifestText;

    const lines = manifestText.split(/\r?\n/);
    const out = [];
    let inCueAdBreak = false;
    let ssaiBlocked = 0;
    let podsBlocked = 0;

    // First pass: strip SCTE-35 CUE-OUT...CUE-IN blocks and ad DATERANGE tags
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const trimmed = line.trim();

      if (trimmed.startsWith('#EXT-X-CUE-OUT')) {
        inCueAdBreak = true;
        ssaiBlocked++;
        continue;
      }
      if (trimmed.startsWith('#EXT-X-CUE-IN')) {
        inCueAdBreak = false;
        continue;
      }
      if (trimmed.startsWith('#EXT-X-DATERANGE') && /(SCTE35|X-AD|interstitial|AD-)/i.test(trimmed)) {
        ssaiBlocked++;
        continue;
      }
      if (trimmed.startsWith('#EXT-X-SCTE35') || trimmed.startsWith('#EXT-X-ASSET')) {
        ssaiBlocked++;
        continue;
      }
      if (inCueAdBreak) {
        if (trimmed.startsWith('#EXTINF')) ssaiBlocked++;
        continue;
      }
      out.push(line);
    }

    // Second pass: drop discontinuity blocks whose segment URIs match ad CDNs/paths
    const cleaned = [];
    let buf = [];
    let inDiscont = false;
    let bufHasAdSeg = false;

    const flushBuf = () => {
      if (!bufHasAdSeg) {
        cleaned.push(...buf);
      } else {
        podsBlocked++;
      }
      buf = [];
      bufHasAdSeg = false;
    };

    for (let i = 0; i < out.length; i++) {
      const line = out[i];
      const trimmed = line.trim();

      if (trimmed === '#EXT-X-DISCONTINUITY') {
        if (inDiscont) flushBuf();
        inDiscont = true;
        buf.push(line);
        continue;
      }

      if (inDiscont) {
        if (trimmed === '#EXT-X-ENDLIST') {
          flushBuf();
          inDiscont = false;
          cleaned.push(line);
          continue;
        }
        buf.push(line);
        if (trimmed && !trimmed.startsWith('#')) {
          if (isAdUrl(trimmed) || AD_SEGMENT_PATTERNS.some((re) => re.test(trimmed))) {
            bufHasAdSeg = true;
          }
        }
      } else {
        cleaned.push(line);
      }
    }
    if (inDiscont) flushBuf();

    if (ssaiBlocked > 0) recordAdBlock('ssai', ssaiBlocked);
    if (podsBlocked > 0) recordAdBlock('pods', podsBlocked);

    return cleaned.join('\n');
  }

  function createAdBlockHlsLoader() {
    if (typeof Hls === 'undefined' || !Hls.DefaultConfig || !Hls.DefaultConfig.loader) {
      return undefined;
    }
    const BaseLoader = Hls.DefaultConfig.loader;
    return class AdBlockHlsLoader extends BaseLoader {
      load(context, config, callbacks) {
        if (state.adShieldEnabled && context && isAdUrl(context.url)) {
          recordAdBlock('trackers', 1);
          callbacks.onSuccess(
            { url: context.url, data: context.responseType === 'arraybuffer' ? new ArrayBuffer(0) : '' },
            { trequest: performance.now(), tfirst: performance.now(), tload: performance.now(), loaded: 0, total: 0 },
            context,
            null
          );
          return;
        }

        const isPlaylist = context && (context.type === 'manifest' || context.type === 'level' || context.type === 'audioTrack');
        if (!isPlaylist) {
          super.load(context, config, callbacks);
          return;
        }

        const wrappedCallbacks = Object.assign({}, callbacks, {
          onSuccess(response, stats, ctx, networkDetails) {
            if (response && typeof response.data === 'string') {
              response.data = stripHlsAds(response.data);
            }
            callbacks.onSuccess(response, stats, ctx, networkDetails);
          },
        });
        super.load(context, config, wrappedCallbacks);
      }
    };
  }

  /* ------------------------------------------------------------------------
     Theme Management (Light / Dark / System)
     ------------------------------------------------------------------------ */

  function applyTheme(pref) {
    localStorage.setItem('tvgo_theme', pref);
    const resolved = pref === 'system'
      ? (window.matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark')
      : pref;
    document.documentElement.setAttribute('data-theme', resolved);
    document.documentElement.setAttribute('data-theme-pref', pref);
    if (el.metaThemeColor) {
      el.metaThemeColor.setAttribute('content', resolved === 'light' ? '#F2F6FC' : '#080B14');
    }
    document.querySelectorAll('.theme-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.themeChoice === pref);
    });
  }

  function initTheme() {
    const saved = localStorage.getItem('tvgo_theme') || 'system';
    applyTheme(saved);
    document.querySelectorAll('.theme-btn').forEach((btn) => {
      btn.addEventListener('click', () => applyTheme(btn.dataset.themeChoice));
    });
    window.matchMedia('(prefers-color-scheme: light)').addEventListener('change', () => {
      if ((localStorage.getItem('tvgo_theme') || 'system') === 'system') {
        applyTheme('system');
      }
    });
  }

  /* ------------------------------------------------------------------------
     Favorites & Recent Persistence
     ------------------------------------------------------------------------ */

  function loadPersistence() {
    try {
      const favs = JSON.parse(localStorage.getItem('tvgo_favorites') || '[]');
      state.favorites = new Set(Array.isArray(favs) ? favs : []);
    } catch (e) {
      state.favorites = new Set();
    }
    try {
      const rec = JSON.parse(localStorage.getItem('tvgo_recent') || '[]');
      state.recent = Array.isArray(rec) ? rec : [];
    } catch (e) {
      state.recent = [];
    }
    updateFavBadge();
  }

  function saveFavorites() {
    localStorage.setItem('tvgo_favorites', JSON.stringify(Array.from(state.favorites)));
    updateFavBadge();
  }

  function updateFavBadge() {
    el.favCountBadge.textContent = state.favorites.size;
  }

  function toggleFavorite(channelId) {
    if (!channelId) return;
    if (state.favorites.has(channelId)) {
      state.favorites.delete(channelId);
    } else {
      state.favorites.add(channelId);
    }
    saveFavorites();
    updateNowPlayingFav();
    renderChannels();
  }

  function pushRecent(channelId) {
    state.recent = [channelId, ...state.recent.filter((id) => id !== channelId)].slice(0, 30);
    localStorage.setItem('tvgo_recent', JSON.stringify(state.recent));
  }

  /* ------------------------------------------------------------------------
     Helpers & Filtering
     ------------------------------------------------------------------------ */

  function getCountryMeta(code) {
    return state.countries.find((c) => c.code === code) || { code, name: code, flag: '🌍', count: 0 };
  }

  function getChannelInitials(name) {
    const words = (name || 'TV').trim().split(/\s+/).filter(Boolean);
    if (words.length >= 2) return (words[0][0] + words[1][0]).toUpperCase();
    return (name || 'TV').slice(0, 2).toUpperCase();
  }

  function getAvatarGradient(name) {
    let hash = 0;
    for (let i = 0; i < name.length; i++) {
      hash = (hash * 31 + name.charCodeAt(i)) >>> 0;
    }
    return AVATAR_GRADIENTS[hash % AVATAR_GRADIENTS.length];
  }

  function getFilteredChannels() {
    let list = state.webChannels;

    if (state.activeView === 'favorites') {
      list = list.filter((ch) => state.favorites.has(ch.id));
    } else if (state.activeView === 'recent') {
      const orderMap = new Map(state.recent.map((id, idx) => [id, idx]));
      list = list
        .filter((ch) => orderMap.has(ch.id))
        .sort((a, b) => orderMap.get(a.id) - orderMap.get(b.id));
    }

    if (state.selectedCountry !== 'ALL') {
      list = list.filter((ch) => ch.country === state.selectedCountry);
    }

    if (state.selectedCategory !== 'ALL') {
      list = list.filter((ch) => ch.group === state.selectedCategory);
    }

    const q = state.searchQuery.trim().toLowerCase();
    if (q) {
      list = list.filter((ch) => {
        const cm = getCountryMeta(ch.country);
        return (
          ch.name.toLowerCase().includes(q) ||
          ch.group.toLowerCase().includes(q) ||
          ch.country.toLowerCase().includes(q) ||
          cm.name.toLowerCase().includes(q) ||
          (ch.language && ch.language.toLowerCase().includes(q))
        );
      });
    }

    return list;
  }

  /* ------------------------------------------------------------------------
     Playback Engine (hls.js + Safari native HLS fallback)
     ------------------------------------------------------------------------ */

  function showPlayerStatus(text, showSpinner = true) {
    el.playerStatusText.textContent = text;
    const spinner = el.playerStatus.querySelector('.spinner');
    if (spinner) spinner.hidden = !showSpinner;
    el.playerStatus.hidden = false;
  }

  function hidePlayerStatus() {
    if (state.statusTimer) {
      clearTimeout(state.statusTimer);
      state.statusTimer = null;
    }
    el.playerStatus.hidden = true;
  }

  function updateNowPlayingFav() {
    if (!state.currentChannel) return;
    const isFav = state.favorites.has(state.currentChannel.id);
    el.favCurrentBtn.disabled = false;
    el.favCurrentBtn.classList.toggle('favorited', isFav);
    el.favCurrentBtn.setAttribute('aria-pressed', String(isFav));
  }

  function startNativeFallback(ch, token, reasonIfBlocked) {
    if (state.playToken !== token) return;
    const video = el.video;
    if (state.hls) {
      state.hls.destroy();
      state.hls = null;
    }
    const canNative = Boolean(video.canPlayType('application/vnd.apple.mpegurl'));
    if (!canNative) {
      showPlayerStatus(reasonIfBlocked || 'Blocked by browser CORS — works in Safari or TvGo Mac / Android TV app', false);
      return;
    }
    video.preload = 'auto';
    video.src = ch.url;
    video.load();
    video.play().catch(() => {});

    const onReady = () => {
      if (state.playToken !== token) return;
      hidePlayerStatus();
    };
    const onErr = () => {
      if (state.playToken !== token) return;
      showPlayerStatus(reasonIfBlocked || 'Stream unavailable in this browser — works in Safari or TvGo Mac / Android TV app', false);
    };
    video.addEventListener('playing', onReady, { once: true });
    video.addEventListener('canplay', onReady, { once: true });
    video.addEventListener('error', onErr, { once: true });

    if (state.statusTimer) clearTimeout(state.statusTimer);
    state.statusTimer = setTimeout(() => {
      if (state.playToken === token && !el.playerStatus.hidden && video.readyState < 2) {
        showPlayerStatus(reasonIfBlocked || 'Timed out connecting — works in Safari or TvGo Mac / Android TV app', false);
      }
    }, 10000);
  }

  function playChannel(ch) {
    if (!ch) return;
    const token = ++state.playToken;
    state.currentChannel = ch;
    pushRecent(ch.id);

    const cm = getCountryMeta(ch.country);
    el.idleHero.hidden = true;
    el.playerStage.classList.add('playing');
    el.npTitle.textContent = ch.name;
    el.npSub.textContent = `${cm.flag} ${cm.name} · ${ch.group}${ch.language ? ' · ' + ch.language : ''}`;
    el.npLiveChip.hidden = false;
    el.npShieldChip.hidden = false;
    el.prevChBtn.disabled = false;
    el.nextChBtn.disabled = false;
    el.pipBtn.disabled = !document.pictureInPictureEnabled;
    updateNowPlayingFav();

    if (ch.logo) {
      el.npLogo.src = ch.logo;
      el.npLogo.hidden = false;
      el.npInitials.hidden = true;
      el.npLogo.onerror = () => {
        el.npLogo.hidden = true;
        el.npInitials.hidden = false;
        el.npInitials.textContent = getChannelInitials(ch.name);
      };
    } else {
      el.npLogo.hidden = true;
      el.npInitials.hidden = false;
      el.npInitials.textContent = getChannelInitials(ch.name);
    }

    if (state.hls) {
      state.hls.destroy();
      state.hls = null;
    }
    if (state.statusTimer) {
      clearTimeout(state.statusTimer);
      state.statusTimer = null;
    }
    const video = el.video;
    video.pause();
    video.removeAttribute('src');
    video.load();

    el.qualityWrap.hidden = true;
    el.qualitySelect.innerHTML = '';

    showPlayerStatus(`Connecting to ${ch.name}…`, true);

    if (typeof Hls !== 'undefined' && Hls.isSupported()) {
      const CustomLoader = createAdBlockHlsLoader();
      const hls = new Hls({
        enableWorker: true,
        lowLatencyMode: false,
        backBufferLength: 30,
        abrEwmaDefaultEstimate: 600000,
        manifestLoadingMaxRetry: 2,
        levelLoadingMaxRetry: 2,
        fragLoadingMaxRetry: 2,
        loader: CustomLoader,
      });
      state.hls = hls;
      hls.loadSource(ch.url);
      hls.attachMedia(video);

      const onPlaying = () => {
        if (state.playToken === token) hidePlayerStatus();
      };
      video.addEventListener('playing', onPlaying, { once: true });
      video.addEventListener('canplay', onPlaying, { once: true });

      hls.on(Hls.Events.MANIFEST_PARSED, (_, data) => {
        if (state.playToken !== token) return;
        populateQualityLevels(hls, data.levels || []);
        showPlayerStatus(`Buffering ${ch.name}…`, true);
        video.play().catch(() => {});
      });

      hls.on(Hls.Events.ERROR, (_, data) => {
        if (state.playToken !== token) return;
        if (!data.fatal && data.type === Hls.ErrorTypes.NETWORK_ERROR && data.details === Hls.ErrorDetails.FRAG_LOAD_ERROR) {
          // Immediately step down quality level if a high-bitrate CDN segment 500s
          if (hls.currentLevel > 0) {
            hls.nextLevel = hls.currentLevel - 1;
          }
          return;
        }
        if (data.fatal) {
          if (!ch.cors) {
            startNativeFallback(
              ch,
              token,
              'Broadcaster blocks browser CORS here — works in Safari (Mac/iPhone) or the TvGo Mac / Android TV app'
            );
          } else if (data.type === Hls.ErrorTypes.NETWORK_ERROR) {
            showPlayerStatus('Reconnecting stream…', true);
            hls.startLoad();
          } else if (data.type === Hls.ErrorTypes.MEDIA_ERROR) {
            hls.recoverMediaError();
          } else {
            showPlayerStatus('Stream temporarily unavailable — try another channel', false);
          }
        }
      });

      state.statusTimer = setTimeout(() => {
        if (state.playToken === token && !el.playerStatus.hidden && video.readyState < 2) {
          showPlayerStatus(
            ch.cors
              ? 'Stream is slow to respond — try another channel or wait a moment'
              : 'Broadcaster blocks browser CORS here — works in Safari or TvGo Mac / Android TV app',
            false
          );
        }
      }, 12000);
    } else {
      startNativeFallback(ch, token);
    }

    // Highlight active card without full re-render if visible
    document.querySelectorAll('.channel-card.active').forEach((c) => c.classList.remove('active'));
    const activeCard = document.querySelector(`.channel-card[data-id="${CSS.escape(ch.id)}"]`);
    if (activeCard) activeCard.classList.add('active');

    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  function populateQualityLevels(hls, levels) {
    if (!levels || levels.length <= 1) {
      el.qualityWrap.hidden = true;
      return;
    }
    el.qualitySelect.innerHTML = '<option value="-1">Auto Quality</option>';
    levels.forEach((lvl, idx) => {
      const opt = document.createElement('option');
      opt.value = String(idx);
      const label = lvl.height ? `${lvl.height}p` : `${Math.round((lvl.bitrate || 0) / 1000)} kbps`;
      opt.textContent = label;
      el.qualitySelect.appendChild(opt);
    });
    el.qualitySelect.onchange = () => {
      hls.currentLevel = Number(el.qualitySelect.value);
    };
    el.qualityWrap.hidden = false;
  }

  function stepChannel(delta) {
    const list = getFilteredChannels();
    if (!list.length) return;
    const idx = state.currentChannel ? list.findIndex((c) => c.id === state.currentChannel.id) : -1;
    const nextIdx = idx === -1 ? 0 : (idx + delta + list.length) % list.length;
    playChannel(list[nextIdx]);
  }

  /* ------------------------------------------------------------------------
     Rendering UI
     ------------------------------------------------------------------------ */

  function countryCountForMode(c) {
    return state.corsOnly ? c.webCount : c.count;
  }

  function renderCountries() {
    const activeCountries = state.countries.filter((c) => countryCountForMode(c) > 0);
    el.countrySummary.textContent = `${activeCountries.length} verified countries`;

    const frag = document.createDocumentFragment();
    const allChip = document.createElement('button');
    allChip.type = 'button';
    allChip.className = `country-chip${state.selectedCountry === 'ALL' ? ' active' : ''}`;
    allChip.innerHTML = `<span>🌍</span><span>All Countries</span><span class="chip-count">${state.webChannels.length}</span>`;
    allChip.onclick = () => selectCountry('ALL');
    frag.appendChild(allChip);

    activeCountries.forEach((c) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `country-chip${state.selectedCountry === c.code ? ' active' : ''}`;
      btn.innerHTML = `<span>${c.flag}</span><span>${escapeHtml(c.name)}</span><span class="chip-count">${countryCountForMode(c)}</span>`;
      btn.onclick = () => selectCountry(c.code);
      frag.appendChild(btn);
    });

    el.countryStrip.innerHTML = '';
    el.countryStrip.appendChild(frag);
    renderCountriesModalGrid();
  }

  function renderCountriesModalGrid() {
    const q = (el.countrySearchInput.value || '').trim().toLowerCase();
    const activeCountries = state.countries.filter((c) => countryCountForMode(c) > 0);
    const filtered = q
      ? activeCountries.filter((c) => c.name.toLowerCase().includes(q) || c.code.toLowerCase().includes(q))
      : activeCountries;

    const frag = document.createDocumentFragment();
    const allTile = document.createElement('button');
    allTile.type = 'button';
    allTile.className = `country-tile${state.selectedCountry === 'ALL' ? ' active' : ''}`;
    allTile.innerHTML = `<span class="country-tile-left"><span>🌍</span><span class="country-tile-name">All Countries</span></span><span class="chip-count">${state.webChannels.length}</span>`;
    allTile.onclick = () => { selectCountry('ALL'); closeModal(); };
    frag.appendChild(allTile);

    filtered.forEach((c) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `country-tile${state.selectedCountry === c.code ? ' active' : ''}`;
      btn.innerHTML = `<span class="country-tile-left"><span>${c.flag}</span><span class="country-tile-name">${escapeHtml(c.name)}</span></span><span class="chip-count">${countryCountForMode(c)}</span>`;
      btn.onclick = () => { selectCountry(c.code); closeModal(); };
      frag.appendChild(btn);
    });

    el.countriesModalGrid.innerHTML = '';
    el.countriesModalGrid.appendChild(frag);
  }

  function renderCategories() {
    const base = state.selectedCountry === 'ALL'
      ? state.webChannels
      : state.webChannels.filter((c) => c.country === state.selectedCountry);

    const counts = new Map();
    base.forEach((c) => counts.set(c.group, (counts.get(c.group) || 0) + 1));

    const sortedCats = Array.from(counts.entries())
      .sort((a, b) => b[1] - a[1])
      .slice(0, 14)
      .map((e) => e[0]);

    if (state.selectedCategory !== 'ALL' && !counts.has(state.selectedCategory)) {
      state.selectedCategory = 'ALL';
    }

    const frag = document.createDocumentFragment();
    const allBtn = document.createElement('button');
    allBtn.type = 'button';
    allBtn.className = `cat-pill${state.selectedCategory === 'ALL' ? ' active' : ''}`;
    allBtn.textContent = 'All Categories';
    allBtn.onclick = () => { state.selectedCategory = 'ALL'; state.pageLimit = 60; renderCategories(); renderChannels(); };
    frag.appendChild(allBtn);

    sortedCats.forEach((cat) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `cat-pill${state.selectedCategory === cat ? ' active' : ''}`;
      btn.textContent = `${cat} (${counts.get(cat)})`;
      btn.onclick = () => { state.selectedCategory = cat; state.pageLimit = 60; renderCategories(); renderChannels(); };
      frag.appendChild(btn);
    });

    el.categoryStrip.innerHTML = '';
    el.categoryStrip.appendChild(frag);
  }

  function renderChannels() {
    const list = getFilteredChannels();
    const visible = list.slice(0, state.pageLimit);
    const cm = state.selectedCountry === 'ALL' ? null : getCountryMeta(state.selectedCountry);

    el.resultsCount.textContent = cm
      ? `${cm.flag} ${cm.name} · Showing ${visible.length} of ${list.length} verified channels`
      : `Showing ${visible.length} of ${list.length} verified channels`;

    el.channelGrid.innerHTML = '';
    if (!list.length) {
      el.emptyState.hidden = false;
      el.loadMoreWrap.hidden = true;
      return;
    }

    el.emptyState.hidden = true;
    const frag = document.createDocumentFragment();

    visible.forEach((ch) => {
      const card = document.createElement('div');
      card.className = `channel-card${state.currentChannel && state.currentChannel.id === ch.id ? ' active' : ''}`;
      card.dataset.id = ch.id;
      card.setAttribute('role', 'button');
      card.tabIndex = 0;

      const country = getCountryMeta(ch.country);
      const isFav = state.favorites.has(ch.id);

      const top = document.createElement('div');
      top.className = 'card-top';

      const logoBox = document.createElement('div');
      logoBox.className = 'card-logo-box';

      const renderFallbackAvatar = () => {
        logoBox.innerHTML = '';
        const av = document.createElement('div');
        av.className = 'card-avatar';
        av.style.background = getAvatarGradient(ch.name);
        av.textContent = getChannelInitials(ch.name);
        logoBox.appendChild(av);
      };

      if (ch.logo) {
        const img = document.createElement('img');
        img.src = ch.logo;
        img.alt = '';
        img.loading = 'lazy';
        img.referrerPolicy = 'no-referrer';
        img.onerror = renderFallbackAvatar;
        logoBox.appendChild(img);
      } else {
        renderFallbackAvatar();
      }

      const actions = document.createElement('div');
      actions.className = 'card-actions';

      const flag = document.createElement('span');
      flag.className = 'card-flag';
      flag.title = country.name;
      flag.textContent = country.flag;

      const favBtn = document.createElement('button');
      favBtn.type = 'button';
      favBtn.className = `card-fav-btn${isFav ? ' favorited' : ''}`;
      favBtn.title = isFav ? 'Remove favorite' : 'Add to favorites';
      favBtn.setAttribute('aria-label', favBtn.title);
      favBtn.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2"/></svg>';
      favBtn.onclick = (e) => {
        e.stopPropagation();
        toggleFavorite(ch.id);
      };

      actions.append(flag, favBtn);
      top.append(logoBox, actions);

      const body = document.createElement('div');
      body.className = 'card-body';

      const title = document.createElement('h4');
      title.className = 'card-title';
      title.textContent = ch.name;

      const meta = document.createElement('div');
      meta.className = 'card-meta';
      const safariTag = ch.cors ? '' : '<span class="card-safari-tag" title="No browser CORS header: plays in Safari or TvGo native apps">Safari / App</span>';
      meta.innerHTML = `<span class="card-cat-tag">${escapeHtml(ch.group)}</span>${safariTag}<span class="card-live"><span class="pulse-dot"></span>LIVE</span>`;

      body.append(title, meta);
      card.append(top, body);

      card.onclick = () => playChannel(ch);
      card.onkeydown = (e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          playChannel(ch);
        }
      };

      frag.appendChild(card);
    });

    el.channelGrid.appendChild(frag);
    el.loadMoreWrap.hidden = visible.length >= list.length;
  }

  function selectCountry(code) {
    state.selectedCountry = code;
    state.pageLimit = 60;
    renderCountries();
    renderCategories();
    renderChannels();
  }

  function openModal() {
    el.countriesModal.hidden = false;
    el.countrySearchInput.focus();
  }

  function closeModal() {
    el.countriesModal.hidden = true;
  }

  function escapeHtml(str) {
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  /* ------------------------------------------------------------------------
     Event Listeners & Data Loading
     ------------------------------------------------------------------------ */

  function bindEvents() {
    el.searchInput.addEventListener('input', (e) => {
      state.searchQuery = e.target.value;
      state.pageLimit = 60;
      renderChannels();
    });

    document.addEventListener('keydown', (e) => {
      if (e.key === '/' && document.activeElement !== el.searchInput && document.activeElement.tagName !== 'INPUT') {
        e.preventDefault();
        el.searchInput.focus();
      } else if (e.key === 'Escape' && !el.countriesModal.hidden) {
        closeModal();
      } else if (e.key === 'Escape' && !el.adShieldPopover.hidden) {
        el.adShieldPopover.hidden = true;
      }
    });

    el.adShieldBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      const willShow = el.adShieldPopover.hidden;
      el.adShieldPopover.hidden = !willShow;
      el.adShieldBtn.setAttribute('aria-expanded', String(willShow));
    });

    document.addEventListener('click', (e) => {
      if (!el.adShieldPopover.hidden && !el.adShieldPopover.contains(e.target) && !el.adShieldBtn.contains(e.target)) {
        el.adShieldPopover.hidden = true;
        el.adShieldBtn.setAttribute('aria-expanded', 'false');
      }
    });

    el.adShieldToggle.addEventListener('change', (e) => {
      state.adShieldEnabled = e.target.checked;
      updateAdShieldUI();
    });

    document.querySelectorAll('.view-tab').forEach((tab) => {
      tab.addEventListener('click', () => {
        state.activeView = tab.dataset.view;
        state.pageLimit = 60;
        document.querySelectorAll('.view-tab').forEach((t) => t.classList.toggle('active', t === tab));
        renderChannels();
      });
    });

    el.prevChBtn.addEventListener('click', () => stepChannel(-1));
    el.nextChBtn.addEventListener('click', () => stepChannel(1));
    el.favCurrentBtn.addEventListener('click', () => {
      if (state.currentChannel) toggleFavorite(state.currentChannel.id);
    });

    el.pipBtn.addEventListener('click', async () => {
      try {
        if (document.pictureInPictureElement) {
          await document.exitPictureInPicture();
        } else if (document.pictureInPictureEnabled && el.video.readyState >= 1) {
          await el.video.requestPictureInPicture();
        }
      } catch (e) {}
    });

    el.theaterBtn.addEventListener('click', () => {
      el.playerStage.classList.toggle('theater');
    });

    el.fullscreenBtn.addEventListener('click', () => {
      if (document.fullscreenElement) {
        document.exitFullscreen();
      } else {
        el.videoFrame.requestFullscreen().catch(() => {});
      }
    });

    el.loadMoreBtn.addEventListener('click', () => {
      state.pageLimit += 60;
      renderChannels();
    });

    el.allCountriesModalBtn.addEventListener('click', openModal);
    el.openCountriesBtn.addEventListener('click', openModal);
    el.closeCountriesModal.addEventListener('click', closeModal);
    el.countriesModal.addEventListener('click', (e) => {
      if (e.target === el.countriesModal) closeModal();
    });
    el.countrySearchInput.addEventListener('input', renderCountriesModalGrid);

    el.surpriseMeBtn.addEventListener('click', () => {
      const pool = getFilteredChannels();
      if (!pool.length) return;
      const pick = pool[Math.floor(Math.random() * Math.min(pool.length, 40))];
      playChannel(pick);
    });

    el.resetFiltersBtn.addEventListener('click', () => {
      state.selectedCountry = 'ALL';
      state.selectedCategory = 'ALL';
      state.activeView = 'all';
      state.searchQuery = '';
      el.searchInput.value = '';
      document.querySelectorAll('.view-tab').forEach((t) => t.classList.toggle('active', t.dataset.view === 'all'));
      renderCountries();
      renderCategories();
      renderChannels();
    });
  }

  function applyChannelMode() {
    state.webChannels = state.corsOnly
      ? state.allChannels.filter((c) => c.cors === true)
      : state.allChannels;
    const activeCountries = state.countries.filter((c) => countryCountForMode(c) > 0);
    el.statsBadge.textContent = `${state.webChannels.length} live channels · ${activeCountries.length} countries`;
  }

  async function initData() {
    try {
      const res = await fetch('./data/channels.json');
      if (!res.ok) throw new Error('HTTP ' + res.status);
      const data = await res.json();
      state.allChannels = data.channels || [];
      state.countries = data.countries || [];
      applyChannelMode();

      if (el.corsOnlyToggle) {
        el.corsOnlyToggle.checked = state.corsOnly;
        el.corsOnlyToggle.addEventListener('change', (e) => {
          state.corsOnly = e.target.checked;
          state.pageLimit = 60;
          applyChannelMode();
          renderCountries();
          renderCategories();
          renderChannels();
        });
      }

      renderCountries();
      renderCategories();
      renderChannels();
    } catch (err) {
      el.statsBadge.textContent = 'Channel catalog failed to load';
      el.resultsCount.textContent = 'Could not load ./data/channels.json';
      el.emptyState.hidden = false;
    }
  }

  // Boot
  installNetworkAdBlocker();
  initTheme();
  loadPersistence();
  updateAdShieldUI();
  bindEvents();
  initData();
})();
