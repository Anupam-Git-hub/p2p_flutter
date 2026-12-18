import {
  Bluetooth,
  CheckCircle2,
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
    badge: 'Internet · #1',
    title: 'Cloudflare Encrypted WebSocket',
    detail: 'PBKDF2-SHA256 (100k) + AES-256-GCM relay compatible with the web HTML.',
    icon: Globe,
  },
  {
    badge: 'Offline · #5 New',
    title: 'Nearby (Bluetooth · Wi-Fi Direct · Hotspot · LAN)',
    detail:
      'Google Nearby Connections for zero-internet BT/Wi-Fi Direct file streams + UDP/WebSocket LAN discovery on Mobile Hotspot.',
    icon: Bluetooth,
  },
  {
    badge: 'Offline · #2',
    title: 'Manual QR / Copy-Paste',
    detail: 'Compressed z./r. SDP pairing via camera scanner or invite text.',
    icon: ShieldCheck,
  },
  {
    badge: 'Backup · #3 & #4',
    title: '3x Public MQTT (Encrypted & Legacy)',
    detail: 'Simultaneous EMQX · HiveMQ · Mosquitto failover signaling.',
    icon: Wifi,
  },
];

const FILES = [
  'flutter_app/pubspec.yaml',
  'flutter_app/android/app/src/main/AndroidManifest.xml',
  'flutter_app/android/app/src/main/kotlin/com/p2proom/app/MainActivity.kt',
  'flutter_app/android/app/src/main/kotlin/com/p2proom/app/P2pForegroundService.kt',
  'flutter_app/lib/services/crypto_service.dart',
  'flutter_app/lib/services/nearby_transport_service.dart',
  'flutter_app/lib/services/signaling_service.dart',
  'flutter_app/lib/services/webrtc_service.dart',
  'flutter_app/lib/services/app_controller.dart',
  'flutter_app/lib/ui/tabs/file_share_tab.dart',
  'flutter_app/lib/ui/tabs/chat_tab.dart',
  'flutter_app/lib/ui/tabs/call_tab.dart',
  'flutter_app/lib/ui/tabs/map_tab.dart',
  'flutter_app/lib/ui/tabs/game_tab.dart',
  '.github/workflows/build-apk.yml',
];

export default function App() {
  return (
    <div className="min-h-screen bg-[#090A0C] text-[#F4F5F7] antialiased">
      <div className="mx-auto max-w-5xl px-5 py-8 sm:px-8">
        {/* Header */}
        <div className="flex flex-wrap items-center justify-between gap-4 border-b border-white/10 pb-6">
          <div className="flex items-center gap-3">
            <div className="grid h-10 w-10 place-items-center rounded-xl bg-emerald-500 text-zinc-950">
              <Smartphone className="h-5 w-5" />
            </div>
            <div>
              <h1 className="text-xl font-bold tracking-tight">
                P2P Room — Native Flutter Android
              </h1>
              <p className="text-xs text-zinc-400">
                Full Dart + Kotlin codebase in <code className="text-emerald-400">flutter_app/</code> · Automated GitHub Actions APK pipeline
              </p>
            </div>
          </div>
          <div className="flex items-center gap-2 rounded-lg border border-emerald-500/30 bg-emerald-500/10 px-3 py-1.5 text-xs font-semibold text-emerald-300">
            <CheckCircle2 className="h-4 w-4" />
            Zero WebView · Native WebRTC & Nearby
          </div>
        </div>

        {/* APK Build Guide */}
        <section className="mt-7 rounded-2xl border border-white/10 bg-[#121418] p-6">
          <div className="flex items-center gap-2.5 text-emerald-400">
            <FolderGit2 className="h-5 w-5" />
            <h2 className="text-base font-bold text-white">
              How to Generate Your .apk Using GitHub
            </h2>
          </div>
          <ol className="mt-4 grid gap-3 text-sm text-zinc-300 sm:grid-cols-2">
            <li className="rounded-xl border border-white/10 bg-black/30 p-4">
              <span className="font-bold text-white">1. Push to GitHub</span>
              <p className="mt-1 text-xs text-zinc-400">
                Use the GitHub export/sync button in AI Studio (or push this repo) to upload{' '}
                <code>flutter_app/</code> and <code>.github/workflows/build-apk.yml</code>.
              </p>
            </li>
            <li className="rounded-xl border border-white/10 bg-black/30 p-4">
              <span className="font-bold text-white">2. Auto-Build Runs</span>
              <p className="mt-1 text-xs text-zinc-400">
                Open your GitHub repository → <strong>Actions</strong> tab → select{' '}
                <em>Build Android APK (Flutter)</em>. Every push triggers a clean Linux build.
              </p>
            </li>
            <li className="rounded-xl border border-white/10 bg-black/30 p-4">
              <span className="font-bold text-white">3. Download the .apk</span>
              <p className="mt-1 text-xs text-zinc-400">
                Scroll to <strong>Artifacts</strong> on the completed workflow run and download{' '}
                <code>p2p-room-android-apk</code> (contains{' '}
                <code>app-arm64-v8a-release.apk</code> & universal <code>app-release.apk</code>).
              </p>
            </li>
            <li className="rounded-xl border border-white/10 bg-black/30 p-4">
              <span className="font-bold text-white">4. Install on Android</span>
              <p className="mt-1 text-xs text-zinc-400">
                Unzip and install <code>app-arm64-v8a-release.apk</code> (recommended for modern phones) or <code>app-release.apk</code>.
              </p>
            </li>
          </ol>
        </section>

        {/* 5 Modes */}
        <section className="mt-7">
          <h2 className="text-base font-bold text-white">
            5 Connection & Transport Modes Built Into Flutter
          </h2>
          <div className="mt-3 grid gap-3 sm:grid-cols-2">
            {MODES.map((m) => {
              const Icon = m.icon;
              return (
                <div
                  key={m.title}
                  className="rounded-2xl border border-white/10 bg-[#121418] p-4"
                >
                  <div className="flex items-center justify-between">
                    <Icon className="h-5 w-5 text-emerald-400" />
                    <span className="rounded-md bg-white/5 px-2 py-0.5 text-[11px] font-semibold text-zinc-300">
                      {m.badge}
                    </span>
                  </div>
                  <h3 className="mt-2.5 text-sm font-bold text-white">{m.title}</h3>
                  <p className="mt-1 text-xs leading-relaxed text-zinc-400">
                    {m.detail}
                  </p>
                </div>
              );
            })}
          </div>
        </section>

        {/* Features Grid */}
        <section className="mt-7 grid gap-3 sm:grid-cols-5">
          {[
            { icon: FileArchive, label: 'Large Files', sub: 'Disk-streamed Internet & Nearby' },
            { icon: MessageSquare, label: 'Chat & Voice', sub: 'Room + DM + Voice Notes' },
            { icon: Video, label: 'HD Calls', sub: 'WebRTC + Screen Share + PiP' },
            { icon: MapPin, label: 'Live Map', sub: 'Keyless Esri / OSM + GPS' },
            { icon: Gamepad2, label: 'Tic-Tac-Toe', sub: 'Peer + Classic/Infinity + Bot' },
          ].map((f) => {
            const Icon = f.icon;
            return (
              <div
                key={f.label}
                className="rounded-xl border border-white/10 bg-[#121418] p-3.5"
              >
                <Icon className="h-4 w-4 text-emerald-400" />
                <div className="mt-2 text-xs font-bold text-white">{f.label}</div>
                <div className="mt-0.5 text-[11px] text-zinc-400">{f.sub}</div>
              </div>
            );
          })}
        </section>

        {/* Generated Files Summary */}
        <section className="mt-7 rounded-2xl border border-white/10 bg-[#121418] p-5">
          <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-zinc-400">
            <Cpu className="h-4 w-4 text-emerald-400" />
            Native Project Files Ready in Workspace
          </div>
          <div className="mt-3 grid gap-1.5 text-xs text-zinc-300 sm:grid-cols-2">
            {FILES.map((path) => (
              <div key={path} className="truncate font-mono text-[11px] text-zinc-300">
                • {path}
              </div>
            ))}
          </div>
        </section>
      </div>
    </div>
  );
}
