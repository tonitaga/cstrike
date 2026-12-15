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
const edgePython = path.join(dataDir, "edge-venv", "Scripts", "python.exe");
const synthesisTimeoutMs = 5500;
const edgeTimeoutMs = 11000;
const googleFallbackTimeoutMs = 2000;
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

function readSpeechConfig() {
  const provider = process.env.INCOM_TTS_PROVIDER?.trim().toLowerCase() || "edge";
  if (provider === "edge") {
    const voice = process.env.INCOM_TTS_EDGE_VOICE?.trim() || "ru-RU-SvetlanaNeural";
    if (!/^ru-RU-[a-zA-Z0-9]+Neural$/.test(voice)) {
      throw new Error("INCOM_TTS_EDGE_VOICE must be a ru-RU Neural voice name");
    }
    return { provider, voice };
  }
  if (provider === "google") {
    return { provider };
  }
  if (provider !== "azure") {
    throw new Error("INCOM_TTS_PROVIDER must be edge, google or azure");
  }

  const region = process.env.INCOM_TTS_AZURE_REGION?.trim().toLowerCase();
  const key = process.env.INCOM_TTS_AZURE_KEY?.trim();
  const voice = process.env.INCOM_TTS_AZURE_VOICE?.trim() || "ru-RU-SvetlanaNeural";
  if (!region || !/^[a-z0-9]+$/.test(region) || !key) {
    throw new Error("Azure Speech requires INCOM_TTS_AZURE_REGION and INCOM_TTS_AZURE_KEY");
  }
  if (!/^ru-RU-[a-zA-Z0-9:.\-]+$/.test(voice)) {
    throw new Error("INCOM_TTS_AZURE_VOICE must be a ru-RU voice name");
  }
  return { provider, region, key, voice };
}

function downloadTts(text, config, timeoutMs = synthesisTimeoutMs) {
  if (config.provider === "azure") {
    // Chat text must stay inside the SSML text node.
    const escaped = text.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f]/g, "")
      .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const body = `<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="ru-RU"><voice name="${config.voice}">${escaped}</voice></speak>`;
    return downloadAudio(`https://${config.region}.tts.speech.microsoft.com/cognitiveservices/v1`, {
      method: "POST",
      headers: {
        "Ocp-Apim-Subscription-Key": config.key,
        "Content-Type": "application/ssml+xml",
        "Content-Length": Buffer.byteLength(body),
        "X-Microsoft-OutputFormat": "audio-24khz-48kbitrate-mono-mp3",
        "User-Agent": "incom_tts",
      },
    }, body);
  }

  const query = new URLSearchParams({ ie: "UTF-8", tl: "ru-RU", client: "tw-ob", q: text });
  const url = "https://translate.google.com/translate_tts?" + query;
  const headers = { "User-Agent": "Mozilla/5.0", Referer: "https://translate.google.com/" };
  return downloadAudio(url, { headers }, undefined, timeoutMs);
}

function downloadAudio(url, options, body, timeoutMs = synthesisTimeoutMs) {
  return new Promise((resolve, reject) => {
    const req = https.request(url, { ...options, signal: AbortSignal.timeout(timeoutMs) }, (res) => {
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
    req.end(body);
  });
}

async function synthesizeToFile(text, config, outputPath) {
  if (config.provider === "edge") {
    try {
      const synthesis = execFileAsync(edgePython, [
        "-I", "-X", "utf8", path.join(__dirname, "edge_speech.py"), config.voice,
      ], { encoding: "buffer", maxBuffer: maxDownloadBytes, timeout: edgeTimeoutMs, windowsHide: true });
      // A child that exits early may close stdin before the write completes.
      synthesis.child.stdin.on("error", () => {});
      synthesis.child.stdin.end(text, "utf8");
      const { stdout } = await synthesis;
      if (!stdout.length) {
        throw new Error("Empty Edge audio");
      }
      fs.writeFileSync(outputPath, stdout);
      return;
    } catch (error) {
      const reason = error.killed ? "timeout" : (error.code ?? error.message);
      console.warn("[incom_tts] Edge TTS failed (" + reason + "); trying Google");
      fs.writeFileSync(outputPath, await downloadTts(text, { provider: "google" }, googleFallbackTimeoutMs));
      return;
    }
  }

  fs.writeFileSync(outputPath, await downloadTts(text, config));
}

async function convertForEngine(text, config) {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "incom_tts-"));
  const tmpIn = path.join(tmpDir, "input.mp3");
  const tmpOut = path.join(tmpDir, "voice.wav");
  try {
    await synthesizeToFile(text, config, tmpIn);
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

async function processRequest(config) {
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
    if (!config) {
      publishFile(statusPath, id + " ERR");
      return;
    }
    const text = decodeChat(buf.subarray(headerEnd + 1));
    if (!text) {
      throw new Error("Empty text");
    }
    const wav = await convertForEngine(text, config);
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
  let config;
  try {
    config = readSpeechConfig();
  } catch (error) {
    console.error("[incom_tts]", error.message);
    // Keep serving failure responses until the operator restarts with valid settings.
  }
  console.log("[incom_tts] Started. Provider: " + (config?.provider ?? "unavailable") + ". DataDir " + dataDir);
  setInterval(() => processRequest(config), 200);
});
