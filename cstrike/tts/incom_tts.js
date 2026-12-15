const fs = require("fs");
const https = require("https");
const net = require("net");
const os = require("os");
const path = require("path");
const { execFile } = require("child_process");
const { createHash } = require("crypto");
const { promisify } = require("util");

const execFileAsync = promisify(execFile);
const dataDir = path.resolve(__dirname, "..", "addons", "amxmodx", "data", "incom_tts");
const requestPath = path.join(dataDir, "request.txt");
const statusPath = path.join(dataDir, "status.txt");
const soundPath = path.join(dataDir, "voice.wav");
const synthesisTimeoutMs = 5500;
const maxDownloadBytes = 1024 * 1024;
const maxAudioSeconds = 6;
let busy = false;

function decodeChat(buf) {
  const utf8 = buf.toString("utf8");
  if (Buffer.from(utf8, "utf8").equals(buf)) {
    return utf8.replace(/^\uFEFF/, "").trim();
  }
  return new TextDecoder("windows-1251").decode(buf).trim();
}

function publishFile(filePath, data) {
  const tmpPath = filePath + ".tmp";
  fs.writeFileSync(tmpPath, data);
  fs.renameSync(tmpPath, filePath);
}

function downloadTts(text) {
  const query = new URLSearchParams({ ie: "UTF-8", tl: "ru-RU", client: "tw-ob", q: text });
  const url = "https://translate.google.com/translate_tts?" + query;
  const headers = { "User-Agent": "Mozilla/5.0", Referer: "https://translate.google.com/" };

  return new Promise((resolve, reject) => {
    const req = https.get(url, { headers, signal: AbortSignal.timeout(synthesisTimeoutMs) }, (res) => {
      res.on("error", reject);
      if (res.statusCode !== 200 || !res.headers["content-type"]?.startsWith("audio/")) {
        res.destroy();
        reject(new Error("Unexpected speech response: HTTP " + res.statusCode));
        return;
      }

      const chunks = [];
      let totalBytes = 0;
      res.on("data", (chunk) => {
        totalBytes += chunk.length;
        if (totalBytes > maxDownloadBytes) {
          req.destroy(new Error("Speech response is too large"));
          return;
        }
        chunks.push(chunk);
      });
      res.on("end", () => resolve(Buffer.concat(chunks)));
    });
    req.on("error", reject);
  });
}

async function convertForEngine(input) {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "incom_tts-"));
  const tmpIn = path.join(tmpDir, "input.mp3");
  const tmpOut = path.join(tmpDir, "voice.wav");
  try {
    fs.writeFileSync(tmpIn, input);
    await execFileAsync("ffmpeg", [
      "-nostdin", "-hide_banner", "-loglevel", "error",
      "-i", tmpIn, "-t", String(maxAudioSeconds), "-map_metadata", "-1",
      "-ac", "1", "-ar", "8000", "-c:a", "pcm_s16le", "-fflags", "+bitexact", tmpOut,
    ], { timeout: 3000, windowsHide: true });
    const output = fs.readFileSync(tmpOut);
    if (output.length <= 44) {
      throw new Error("Empty WAV");
    }
    return output;
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

async function processRequest() {
  if (busy) {
    return;
  }
  let buf;
  try {
    buf = fs.readFileSync(requestPath);
    fs.unlinkSync(requestPath);
  } catch (error) {
    if (error.code !== "ENOENT") {
      console.error("[incom_tts] Cannot read request:", error.message);
    }
    return;
  }

  const headerEnd = buf.indexOf(10);
  const id = buf.subarray(0, headerEnd).toString("ascii").trim();
  if (headerEnd < 0 || !/^\d+-\d+$/.test(id)) {
    return;
  }
  busy = true;
  try {
    const text = decodeChat(buf.subarray(headerEnd + 1));
    if (!text) {
      throw new Error("Empty text");
    }
    const wav = await convertForEngine(await downloadTts(text));
    publishFile(soundPath, wav);
    publishFile(statusPath, id + " OK");
    console.log("[incom_tts] Speech ready");
  } catch (error) {
    console.error("[incom_tts]", error.message);
    try {
      publishFile(statusPath, id + " ERR");
    } catch (statusError) {
      console.error("[incom_tts] Cannot write status:", statusError.message);
    }
  } finally {
    busy = false;
  }
}

fs.mkdirSync(dataDir, { recursive: true });
const instanceKey = createHash("sha256").update(fs.realpathSync(dataDir).toLowerCase()).digest("hex");
// Windows closes the pipe when the worker exits, including after a crash.
const instancePipe = net.createServer((socket) => socket.end());
instancePipe.on("error", (error) => {
  console.error("[incom_tts]", error.code === "EADDRINUSE" ? "Already running" : error.message);
  process.exitCode = error.code === "EADDRINUSE" ? 2 : 1;
});
instancePipe.listen("\\\\.\\pipe\\incom_tts_" + instanceKey, () => {
  console.log("[incom_tts] Started. DataDir " + dataDir);
  setInterval(processRequest, 200);
});
