import { useState } from 'react';
import {
  Bluetooth,
  ChevronDown,
  Cpu,
  FileArchive,
  FolderGit2,
  Gamepad2,
  Globe,
  MapPin,
  MessageSquare,
  ShieldCheck,
  Smartphone,
  Video,
  Wifi,
} from 'lucide-react';

const MODES = [
  {
    rank: '#1',
    channel: 'Internet',
    title: 'Cloudflare Encrypted WebSocket',
    detail:
      'PBKDF2-SHA256 (100k) + AES-256-GCM relay fully interoperable with the web client.',
    icon: Globe,
  },
  {
    rank: '#2',
    channel: 'Offline',
    title: 'Manual QR / Copy-Paste',
    detail: 'Compressed z./r. SDP pairing via camera scanner or invite text.',
    icon: ShieldCheck,
  },
  {
    rank: '#3',
    channel: 'Backup',
    title: '3x Public MQTT (Encrypted)',
    detail: 'Simultaneous EMQX · HiveMQ · Mosquitto encrypted failover signaling.',
    icon: Wifi,
  },
  {
    rank: '#4',
    channel: 'Legacy',
    title: 'Open MQTT Broadcast',
    detail: 'Plaintext MQTT topic fallback for legacy web clients.',
    icon: Wifi,
  },
  {
    rank: '#5',
    channel: 'Offline',
    title: 'Nearby (Bluetooth · Wi-Fi Direct · Hotspot · LAN)',
    detail:
      'Google Nearby Connections for zero-internet BT/Wi-Fi Direct file streams plus UDP/WebSocket LAN discovery on Mobile Hotspot.',
    icon: Bluetooth,
  },
];

const BUILD_STEPS = [
  {
    step: '01',
    title: 'Push workspace to GitHub',
    note: 'Upload flutter_app/ and .github/workflows/build-apk.yml using the GitHub sync panel.',
  },
  {
    step: '02',
    title: 'Automated Linux build runs',
    note: 'Every push triggers Actions → Build Android APK (Flutter) with zero manual setup.',
  },
  {
    step: '03',
    title: 'Download release artifacts',
    note: 'Grab p2p-room-android-apk (per-ABI split APKs: arm64-v8a, armeabi-v7a, x86_64) from the finished run.',
  },
  {
    step: '04',
    title: 'Install & connect peer-to-peer',
    note: 'Launch directly on Android with native WebRTC, MediaProjection screen share, and Nearby.',
  },
];

const FEATURES = [
  {
    icon: FileArchive,
    label: 'Large Files',
    sub: 'Disk-streamed Internet & Nearby',
  },
  {
    icon: MessageSquare,
    label: 'Chat & Voice',
    sub: 'Room · DM · Voice Notes',
  },
  {
    icon: Video,
    label: 'HD Calls',
    sub: 'WebRTC · Screen Share · PiP',
  },
  {
    icon: MapPin,
    label: 'Live Map',
    sub: 'Keyless Esri / OSM · GPS',
  },
  {
    icon: Gamepad2,
    label: 'Tic-Tac-Toe',
    sub: 'Peer · Classic/Infinity · Bot',
  },
];

const FILES = [
  'flutter_app/pubspec.yaml',
  'flutter_app/android/app/src/main/AndroidManifest.xml',
  'flutter_app/android/app/src/main/res/xml/p2p_file_paths.xml',
  'flutter_app/android/app/src/main/kotlin/com/p2proom/app/MainActivity.kt',
  'flutter_app/android/app/src/main/kotlin/com/p2proom/app/P2pForegroundService.kt',
  'flutter_app/android/app/src/main/kotlin/com/p2proom/app/ScreenShareService.kt',
  'flutter_app/lib/services/crypto_service.dart',
  'flutter_app/lib/services/nearby_transport_service.dart',
  'flutter_app/lib/services/signaling_service.dart',
  'flutter_app/lib/services/webrtc_service.dart',
  'flutter_app/lib/services/app_controller.dart',
  'flutter_app/lib/ui/theme/app_theme.dart',
  'flutter_app/lib/ui/screens/lobby_screen.dart',
  'flutter_app/lib/ui/screens/room_shell_screen.dart',
  'flutter_app/lib/ui/tabs/file_share_tab.dart',
  'flutter_app/lib/ui/tabs/chat_tab.dart',
  'flutter_app/lib/ui/tabs/call_tab.dart',
  'flutter_app/lib/ui/tabs/map_tab.dart',
  'flutter_app/lib/ui/tabs/game_tab.dart',
  '.github/workflows/build-apk.yml',
];

export default function App() {
  const [selectedRank, setSelectedRank] = useState('#1');
  const activeMode = MODES.find((m) => m.rank === selectedRank) ?? MODES[0];

  return (
    <div className="min-h-screen bg-[#090A0D] text-[#F4F5F7]">
      {/* Floating sticky top bar (backdrop-blur-md strictly on floating header overlay) */}
      <header className="sticky top-0 z-30 border-b border-white/10 bg-[#090A0D]/80 backdrop-blur-md">
        <div className="mx-auto flex max-w-6xl items-center justify-between gap-8 px-6 py-3.5 sm:px-10">
          <div className="flex items-center gap-3 whitespace-nowrap shrink-0">
            <span className="grid h-8 w-8 place-items-center rounded-xl border border-emerald-500/30 bg-emerald-500/15 text-emerald-400">
              <Smartphone className="h-4 w-4" strokeWidth={1.5} />
            </span>
            <span className="font-[var(--font-display)] text-base font-bold tracking-tight text-white">
              P2P Room
            </span>
          </div>

          <nav className="hidden md:flex items-center gap-7 text-sm font-medium text-zinc-400">
            <a
              href="#lobby-overview"
              className="snappy-transition whitespace-nowrap shrink-0 hover:text-white"
            >
              APK Guide
            </a>
            <a
              href="#modes"
              className="snappy-transition whitespace-nowrap shrink-0 hover:text-white"
            >
              Transports
            </a>
            <a
              href="#capabilities"
              className="snappy-transition whitespace-nowrap shrink-0 hover:text-white"
            >
              Capabilities
            </a>
            <a
              href="#files"
              className="snappy-transition whitespace-nowrap shrink-0 hover:text-white"
            >
              Source Tree
            </a>
          </nav>

          <a
            href="#modes"
            className="snappy-transition whitespace-nowrap shrink-0 rounded-xl bg-white px-4 py-2 text-xs font-semibold text-zinc-950 hover:bg-zinc-200"
          >
            5 Transports
          </a>
        </div>
      </header>

      <main className="mx-auto max-w-6xl px-6 py-10 sm:px-10 sm:py-14 space-y-14">
        {/* Centered Crisp Split Card */}
        <section
          id="lobby-overview"
          className="snappy-enter rounded-3xl border border-white/10 bg-[#101216] p-6 sm:p-8"
        >
          <div className="grid gap-8 lg:grid-cols-12 lg:items-stretch">
            {/* Left column: clear step hierarchy & numbered plain-English status notes */}
            <div className="flex flex-col justify-between space-y-6 lg:col-span-6 lg:border-r lg:border-white/10 lg:pr-8">
              <div className="space-y-3">
                <p className="text-xs font-medium text-zinc-400">
                  Native Flutter Android <span aria-hidden="true">·</span> Zero WebView{' '}
                  <span aria-hidden="true">·</span> Direct WebRTC &amp; Nearby
                </p>
                <h1 className="text-2xl font-bold tracking-[-0.03em] text-white sm:text-3xl">
                  Direct peer-to-peer rooms, zero accounts.
                </h1>
                <p className="text-sm leading-relaxed text-zinc-400">
                  Full Dart + Kotlin source in{' '}
                  <code className="text-emerald-400">flutter_app/</code> built cleanly via GitHub
                  Actions.
                </p>
              </div>

              <ol className="space-y-3.5 border-t border-white/10 pt-5">
                {BUILD_STEPS.map((item) => (
                  <li key={item.step} className="flex items-start gap-3">
                    <span className="mt-0.5 font-mono text-xs font-semibold text-emerald-400 tabular-nums shrink-0">
                      {item.step}
                    </span>
                    <div className="min-w-0">
                      <h2 className="text-sm font-semibold text-white">{item.title}</h2>
                      <p className="mt-0.5 text-xs leading-relaxed text-zinc-400">{item.note}</p>
                    </div>
                  </li>
                ))}
              </ol>
            </div>

            {/* Right column: crisp transport inspector / pre-session layout preview */}
            <div className="flex flex-col justify-between space-y-5 lg:col-span-6">
              <div className="space-y-4">
                <div className="flex items-center justify-between border-b border-white/10 pb-3">
                  <div className="flex items-center gap-2">
                    <FolderGit2 className="h-4 w-4 text-emerald-400" strokeWidth={1.5} />
                    <h3 className="text-sm font-semibold text-white">
                      Pre-Session Transport Architecture
                    </h3>
                  </div>
                  <span className="font-mono text-xs text-zinc-400 tabular-nums">
                    Ranked #1–#5
                  </span>
                </div>

                {/* Dropdown selector with subtle rank tags */}
                <div className="space-y-1.5">
                  <label
                    htmlFor="transport-select"
                    className="block text-xs font-medium text-zinc-300"
                  >
                    Connection method
                  </label>
                  <div className="relative">
                    <select
                      id="transport-select"
                      value={selectedRank}
                      onChange={(e) => setSelectedRank(e.target.value)}
                      className="snappy-transition w-full appearance-none rounded-xl border border-white/10 bg-[#151820] px-3.5 py-2.5 pr-10 text-sm font-medium text-white focus:border-emerald-500/60 focus:outline-none"
                    >
                      {MODES.map((m) => (
                        <option key={m.rank} value={m.rank}>
                          {m.rank} · {m.channel} — {m.title}
                        </option>
                      ))}
                    </select>
                    <ChevronDown
                      className="pointer-events-none absolute right-3 top-1/2 h-4 w-4 -translate-y-1/2 text-zinc-400"
                      strokeWidth={1.5}
                    />
                  </div>
                </div>

                {/* Clean mono inputs for Room ID & Passphrase (interactive reference matching Flutter) */}
                <div className="grid gap-3 sm:grid-cols-2">
                  <div className="space-y-1.5">
                    <span className="block text-xs font-medium text-zinc-300">Room ID format</span>
                    <div className="rounded-xl border border-white/10 bg-[#151820] px-3.5 py-2.5 font-mono text-xs text-zinc-200 tabular-nums">
                      amber-river-42
                    </div>
                  </div>
                  <div className="space-y-1.5">
                    <span className="block text-xs font-medium text-zinc-300">
                      Passphrase (optional)
                    </span>
                    <div className="rounded-xl border border-white/10 bg-[#151820] px-3.5 py-2.5 font-mono text-xs text-zinc-400 tabular-nums">
                      AES-256-GCM lock
                    </div>
                  </div>
                </div>

                {/* Selected transport detail card (rounded-2xl) */}
                <div className="rounded-2xl border border-white/10 bg-[#14171E] p-4">
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2 text-xs text-zinc-400">
                      <span className="font-mono font-semibold text-emerald-400 tabular-nums">
                        {activeMode.rank}
                      </span>
                      <span aria-hidden="true">·</span>
                      <span>{activeMode.channel}</span>
                    </div>
                    <activeMode.icon className="h-4 w-4 text-emerald-400" strokeWidth={1.5} />
                  </div>
                  <h4 className="mt-2 text-sm font-semibold text-white">{activeMode.title}</h4>
                  <p className="mt-1 text-xs leading-relaxed text-zinc-400">{activeMode.detail}</p>
                </div>
              </div>

              <div className="flex flex-wrap items-center justify-between gap-3 border-t border-white/10 pt-4 text-xs text-zinc-400">
                <span>
                  Output artifacts:{' '}
                  <code className="text-zinc-200">app-arm64-v8a-release.apk</code>
                </span>
                <a
                  href="#files"
                  className="snappy-transition whitespace-nowrap shrink-0 rounded-xl border border-white/10 bg-white/[0.04] px-3.5 py-2 font-medium text-white hover:bg-white/[0.08]"
                >
                  Inspect {FILES.length} source files
                </a>
              </div>
            </div>
          </div>
        </section>

        {/* 5 Modes */}
        <section id="modes" className="space-y-5">
          <div className="flex items-center justify-between border-b border-white/10 pb-3.5">
            <h2 className="text-lg font-bold tracking-[-0.02em] text-white">
              5 Connection &amp; Transport Modes Built Into Flutter
            </h2>
            <span className="font-mono text-xs text-zinc-400 tabular-nums">IPv4 · IPv6 · BT</span>
          </div>

          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {MODES.map((m) => {
              const Icon = m.icon;
              return (
                <div
                  key={m.rank}
                  className="snappy-transition rounded-2xl border border-white/10 bg-[#101216] p-5 hover:border-white/20"
                >
                  <div className="flex items-center justify-between gap-3">
                    <div className="flex items-center gap-2 text-xs text-zinc-400">
                      <span className="font-mono font-semibold text-emerald-400 tabular-nums">
                        {m.rank}
                      </span>
                      <span aria-hidden="true">·</span>
                      <span>{m.channel}</span>
                    </div>
                    <Icon className="h-4 w-4 text-zinc-400" strokeWidth={1.5} />
                  </div>
                  <h3 className="mt-3 text-[15px] font-semibold tracking-[-0.01em] text-white">
                    {m.title}
                  </h3>
                  <p className="mt-1.5 text-xs leading-relaxed text-zinc-400">{m.detail}</p>
                </div>
              );
            })}
          </div>
        </section>

        {/* Features */}
        <section id="capabilities" className="space-y-5">
          <div className="border-b border-white/10 pb-3.5">
            <h2 className="text-lg font-bold tracking-[-0.02em] text-white">Core Capabilities</h2>
          </div>

          <div className="grid gap-3 sm:grid-cols-5">
            {FEATURES.map((f) => {
              const Icon = f.icon;
              return (
                <div
                  key={f.label}
                  className="rounded-2xl border border-white/10 bg-[#101216] p-4"
                >
                  <Icon className="h-4 w-4 text-emerald-400" strokeWidth={1.5} />
                  <h4 className="mt-3 text-sm font-semibold text-white">{f.label}</h4>
                  <p className="mt-1 text-xs leading-snug text-zinc-400">{f.sub}</p>
                </div>
              );
            })}
          </div>
        </section>

        {/* Source Tree Summary */}
        <section id="files" className="space-y-5">
          <div className="flex items-center justify-between border-b border-white/10 pb-3.5">
            <div className="flex items-center gap-2.5">
              <Cpu className="h-4 w-4 text-emerald-400" strokeWidth={1.5} />
              <h2 className="text-lg font-bold tracking-[-0.02em] text-white">
                Native Project Files Ready in Workspace
              </h2>
            </div>
            <span className="font-mono text-xs text-zinc-400 tabular-nums">
              {FILES.length} key modules
            </span>
          </div>

          <div className="grid gap-x-8 gap-y-2 rounded-2xl border border-white/10 bg-[#101216] p-5 sm:grid-cols-2">
            {FILES.map((path) => (
              <div
                key={path}
                className="truncate border-b border-white/[0.06] py-1.5 font-mono text-[11.5px] text-zinc-300 last:border-b-0"
              >
                {path}
              </div>
            ))}
          </div>
        </section>
      </main>
    </div>
  );
}
