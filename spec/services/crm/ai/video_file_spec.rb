# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Ai::VideoFile, :video_files do
  def read(bytes, &)
    described_class.open(video_path(bytes), &)
  end

  def refused(code)
    raise_error(Crm::Ai::MediaError, code)
  end

  def working_folders
    Dir.glob(File.join(Dir.tmpdir, 'video2*'))
  end

  it 'takes a few small frames spread over the video, and its sound in one track' do
    read(video_bytes(seconds: 12, size: '1920x1080')) do |video|
      frames = video.frames

      expect(video.seconds).to be_within(0.5).of(12)
      expect(frames.size).to eq(6)
      expect(frames.map { |frame| [frame.width, frame.height] }.uniq).to eq([[768, 432]])
      expect(frames.map(&:bytes).uniq.size).to eq(6)
      expect(video.sound).to have_attributes(format: 'flac', seconds: be_within(0.5).of(12))
    end
  end

  it 'takes fewer frames of a short video, without growing them' do
    read(video_bytes(seconds: 3)) do |video|
      expect(video.frames.map { |frame| [frame.width, frame.height] }).to eq([[320, 240], [320, 240]])
    end
  end

  it 'has no sound when the video has none' do
    read(video_bytes(sound: false)) { |video| expect(video.sound).to be_nil }
  end

  it 'measures a recording that does not say how long it is' do
    read(video_bytes(:webm, seconds: 4)) do |video|
      expect(video.seconds).to be_within(0.5).of(4)
      expect(video.frames.size).to be >= 2
      expect(video.sound.format).to eq('flac')
    end
  end

  it 'tells a file with only sound' do
    read(video_bytes(:sound_only)) do |video|
      expect(video.picture?).to be(false)
      expect { video.frames }.to refused('video_unreadable')
    end
  end

  it 'refuses what is not a video, also a list of addresses with the name of one' do
    playlist = "#EXTM3U\n#EXTINF:1,\nhttp://127.0.0.1:9/secret.ts\n"

    expect { read(playlist) { |video| video } }.to refused('video_format')
    expect { read('') { |video| video } }.to refused('video_format')
  end

  it 'refuses a broken one' do
    broken = "\x00\x00\x00\x18ftypmp42".b + ('x' * 2_000)

    expect { read(broken, &:frames) }.to refused('video_unreadable')
  end

  it 'refuses a long, a heavy or a huge one' do
    stub_const("#{described_class}::MAX_SECONDS", 2)
    expect { read(video_bytes, &:frames) }.to refused('video_too_long')

    stub_const("#{described_class}::MAX_PIXELS", 100)
    stub_const("#{described_class}::MAX_SECONDS", 60)
    expect { read(video_bytes, &:frames) }.to refused('video_too_big')

    expect { described_class.check_size!(described_class::MAX_BYTES + 1) }.to refused('video_too_big')
  end

  it 'gives up when ffmpeg is not there' do
    allow(Process).to receive(:spawn).and_raise(Errno::ENOENT)

    expect { read(video_bytes, &:frames) }.to refused('video_unreadable')
  end

  it 'erases what it made, also after a failure' do
    bytes = video_bytes
    before = working_folders

    read(bytes, &:frames)
    expect { read(bytes) { |video| video.frames && raise('stop') } }.to raise_error('stop')

    expect(working_folders).to eq(before)
  end
end
