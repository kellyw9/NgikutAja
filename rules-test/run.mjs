// Jalankan tes di emulator sementara (firebase.json di folder ini: port 8181, project demo-ngikutaja),
// lalu bereskan emulator yang tertinggal. Di Windows, Firebase CLI kadang gagal menghentikan proses
// java emulator, sehingga run berikutnya gagal "port taken". Yang dihentikan HANYA proses java
// cloud-firestore-emulator dengan --port 8181 dan --project_id demo-ngikutaja (milik tes ini).
import { spawnSync } from 'node:child_process';

const test = 'node --test --test-reporter=spec rules.test.mjs';
const run = spawnSync(`firebase emulators:exec --only firestore --project demo-ngikutaja --config firebase.json "${test}"`, {
  stdio: 'inherit',
  shell: true,
});

if (process.platform === 'win32') {
  const ps =
    "Get-CimInstance Win32_Process -Filter \"Name='java.exe'\" | " +
    "Where-Object { $_.CommandLine -like '*cloud-firestore-emulator*' -and $_.CommandLine -like '*--port 8181 *' -and $_.CommandLine -like '*demo-ngikutaja*' } | " +
    'ForEach-Object { Stop-Process -Id $_.ProcessId -Force; Write-Output "Emulator tertinggal dihentikan (pid $($_.ProcessId))" }';
  spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', ps], { stdio: 'inherit' });
}

process.exit(run.status ?? 1);
