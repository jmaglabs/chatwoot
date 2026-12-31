# frozen_string_literal: true

# Made-up videos, drawn by ffmpeg (a test pattern and a tone), for the specs tagged :video_files.
module VideoFileHelpers
  MADE = {} # rubocop:disable Style/MutableConstant

  # kind: :mp4; :webm, as a browser records it, without saying how long it is; or :sound_only.
  def video_bytes(kind = :mp4, seconds: 6, size: '320x240', sound: true)
    MADE[[kind, seconds, size, sound]] ||= Dir.mktmpdir do |folder|
      path = File.join(folder, 'made')
      picture = ['-f', 'lavfi', '-i', "testsrc=size=#{size}:rate=10:duration=#{seconds}"]
      tone = ['-f', 'lavfi', '-i', "sine=duration=#{seconds}"]
      arguments = {
        mp4: [*picture, *(tone if sound), '-c:v', 'mpeg4', '-c:a', 'aac', '-f', 'mp4', path],
        webm: [*picture, *(tone if sound), '-c:v', 'libvpx', '-c:a', 'libopus', '-f', 'webm', '-live', '1', 'pipe:1'],
        sound_only: [*tone, '-c:a', 'aac', '-f', 'mp4', path]
      }.fetch(kind)
      made = kind == :webm ? { out: path } : {}
      system('ffmpeg', '-nostdin', '-v', 'error', '-y', *arguments, **made, exception: true)
      File.binread(path)
    end
  end

  def video_path(bytes)
    File.join(Dir.mktmpdir, 'video').tap { |path| File.binwrite(path, bytes) }
  end
end

RSpec.configure do |config|
  config.include VideoFileHelpers, :video_files
end
