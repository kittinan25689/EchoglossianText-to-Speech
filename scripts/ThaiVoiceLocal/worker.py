"""Offline Thai female speech worker; stdin JSON, stdout PCM WAV, no network."""
import contextlib
import io
import json
import os
import socket
import sys
import wave

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"

def no_network(*args, **kwargs):
    raise RuntimeError("Offline voice: network disabled")

socket.socket.connect = no_network
socket.socket.connect_ex = no_network
socket.create_connection = no_network
socket.getaddrinfo = no_network

def synthesize(text, speed):
    import numpy as np
    from pythaitts import TTS
    tts = TTS(pretrained="makham_paradee", intra_op_threads=2)
    chunks = []
    # The documented stream API splits text at the model phoneme limit.
    for chunk in tts.stream(text, return_type="waveform", max_phonemes=350, speed=speed):
        audio = np.asarray(chunk, dtype=np.float32).reshape(-1)
        if audio.size:
            chunks.append(audio)
    if not chunks:
        raise ValueError("No audio generated")
    audio = np.concatenate(chunks)
    if audio.size > 24_000 * 180 or not np.all(np.isfinite(audio)):
        raise ValueError("Invalid or oversized audio")
    pcm = (np.clip(audio, -1, 1) * 32767).astype("<i2")
    result = io.BytesIO()
    with wave.open(result, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(24000)
        wf.writeframes(pcm.tobytes())
    return result.getvalue()

def main():
    if "--self-test" in sys.argv:
        # Test the exact bundled worker, including Thai digits and English text.
        with contextlib.redirect_stdout(sys.stderr):
            wav = synthesize("สวัสดีค่ะ นักรบแห่งแสง ยินดีต้อนรับ มี 3 ภารกิจใน FFXIV", 1.0)
        with wave.open(io.BytesIO(wav), "rb") as wf:
            assert wf.getframerate() == 24000 and wf.getnframes() > 2400
        print("Offline Thai female voice smoke test passed:", len(wav), "bytes")
        return
    data = json.loads(sys.stdin.buffer.read(65536).decode("utf-8"))
    text = data["text"]
    speed = float(data["speed"])
    if not isinstance(text, str) or not 0 < len(text) <= 2000 or not 0.5 <= speed <= 1.5:
        raise ValueError("Invalid speech request")
    with contextlib.redirect_stdout(sys.stderr):
        wav = synthesize(text, speed)
    sys.stdout.buffer.write(wav)
    sys.stdout.buffer.flush()

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        # Never echo translated dialogue or request JSON to logs.
        print(type(e).__name__, file=sys.stderr)
        sys.exit(1)
