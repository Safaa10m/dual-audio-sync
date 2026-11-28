import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:fftea/fftea.dart';
import 'package:ffmpeg_kit_flutter_audio/ffmpeg_kit.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

class AutoSyncEngine {
  final Player videoPlayer;
  final Player audioPlayer;

  AutoSyncEngine({
    required this.videoPlayer,
    required this.audioPlayer,
  });

  Future<void> applyManualOffset(double offsetSeconds) async {
    final videoPos = videoPlayer.state.position;
    final targetAudioMs = videoPos.inMilliseconds + (offsetSeconds * 1000).round();
    final clampedMs = targetAudioMs < 0 ? 0 : targetAudioMs;
    await audioPlayer.seek(Duration(milliseconds: clampedMs));
  }

  Future<double> detectAndSync({
    required String videoUrl,
    required String audioUrl,
    int sampleRate = 8000,
    int analysisSeconds = 15,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final videoWav = File('${tempDir.path}/vid_$ts.wav');
    final audioWav = File('${tempDir.path}/aud_$ts.wav');

    try {
      await _extractPcmWav(
        inputUrl: videoUrl,
        outputWav: videoWav,
        sampleRate: sampleRate,
        durationSeconds: analysisSeconds,
      );
      await _extractPcmWav(
        inputUrl: audioUrl,
        outputWav: audioWav,
        sampleRate: sampleRate,
        durationSeconds: analysisSeconds,
      );

      final vidSamples = _readWavSamples(videoWav);
      final audSamples = _readWavSamples(audioWav);

      if (vidSamples.isEmpty || audSamples.isEmpty) {
        throw Exception('Empty PCM audio samples');
      }

      final vidEnv = _computeSpectralEnvelope(vidSamples, sampleRate);
      final audEnv = _computeSpectralEnvelope(audSamples, sampleRate);

      final offsetSec = _findBestLagSeconds(
        reference: vidEnv,
        target: audEnv,
        frameRate: sampleRate / 256.0,
      );

      await applyManualOffset(offsetSec);
      return offsetSec;
    } finally {
      if (await videoWav.exists()) await videoWav.delete();
      if (await audioWav.exists()) await audioWav.delete();
    }
  }

  Future<void> _extractPcmWav({
    required String inputUrl,
    required File outputWav,
    required int sampleRate,
    required int durationSeconds,
  }) async {
    final cmd =
        '-y -t $durationSeconds -i "$inputUrl" -ac 1 -ar $sampleRate -f wav "${outputWav.path}"';
    final session = await FFmpegKit.execute(cmd);
    final returnCode = await session.getReturnCode();
    if (returnCode == null || !returnCode.isValueSuccess()) {
      throw Exception('FFmpeg failed for $inputUrl');
    }
  }

  Float64List _readWavSamples(File wavFile) {
    final bytes = wavFile.readAsBytesSync();
    if (bytes.length <= 44) return Float64List(0);
    final pcmBytes = bytes.sublist(44);
    final sampleCount = pcmBytes.length ~/ 2;
    final samples = Float64List(sampleCount);
    final data = ByteData.sublistView(pcmBytes);
    for (int i = 0; i < sampleCount; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return samples;
  }

  List<double> _computeSpectralEnvelope(Float64List samples, int sampleRate) {
    const fftSize = 512;
    const hopSize = 256;
    final fft = FFT(fftSize);
    final window = Window.hann(fftSize);
    final envelope = <double>[];

    for (int start = 0; start + fftSize <= samples.length; start += hopSize) {
      final frame = Float64List(fftSize);
      for (int i = 0; i < fftSize; i++) {
        frame[i] = samples[start + i] * window[i];
      }
      final spectrum = fft.realFft(frame);
      double energy = 0.0;
      for (int bin = 1; bin < spectrum.length ~/ 2; bin++) {
        final re = spectrum[bin].x;
        final im = spectrum[bin].y;
        energy += sqrt(re * re + im * im);
      }
      envelope.add(log(1.0 + energy));
    }
    return envelope;
  }

  double _findBestLagSeconds({
    required List<double> reference,
    required List<double> target,
    required double frameRate,
  }) {
    final maxLag = min(reference.length, target.length) - 1;
    if (maxLag <= 0) return 0.0;

    double bestScore = double.negativeInfinity;
    int bestLag = 0;

    for (int lag = -maxLag; lag <= maxLag; lag++) {
      double dot = 0.0;
      double normRef = 0.0;
      double normTgt = 0.0;
      int count = 0;

      for (int i = 0; i < reference.length; i++) {
        final j = i + lag;
        if (j >= 0 && j < target.length) {
          final r = reference[i];
          final t = target[j];
          dot += r * t;
          normRef += r * r;
          normTgt += t * t;
          count++;
        }
      }

      if (count > 0 && normRef > 0 && normTgt > 0) {
        final score = dot / sqrt(normRef * normTgt);
        if (score > bestScore) {
          bestScore = score;
          bestLag = lag;
        }
      }
    }

    return bestLag / frameRate;
  }
}
