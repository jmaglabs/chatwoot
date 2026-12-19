# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Ai::AudioFile do
  def bytes(name)
    file_fixture("audio/#{name}").binread
  end

  # One second of silence, 8 kHz.
  def wav(seconds)
    size = 8_000 * 2 * seconds
    format = [16, 1, 1, 8_000, 16_000, 2, 16].pack('VvvVVvv')
    "RIFF#{[36 + size].pack('V')}WAVEfmt #{format}data#{[size].pack('V')}".b + ("\0".b * size)
  end

  %w[ogg webm m4a aac mp3 flac].each do |format|
    it "knows a #{format} by its bytes and how long it is" do
      audio = described_class.new(bytes("tone.#{format}"))

      expect(audio.format).to eq(format)
      expect(audio.seconds).to be_within(0.2).of(2)
      audio.with_path do |path|
        expect(path).to end_with(".#{format}")
        expect(File.binread(path)).to eq(audio.bytes)
      end
    end
  end

  it 'reads the length of a wav and refuses more than 10 minutes' do
    expect(described_class.new(wav(3)).seconds).to eq(3)
    expect { described_class.new(wav(601)) }.to raise_error(Crm::Ai::MediaError, 'audio_too_long')
  end

  it 'estimates the length of a file that does not say it' do
    audio = described_class.new("\x1A\x45\xDF\xA3".b + ("\0".b * 40_000))

    expect(audio.seconds).to be_within(1).of(10)
  end

  it 'refuses a big file, also before the download, an empty one and what is not audio' do
    expect { described_class.check_size!(described_class::MAX_BYTES + 1) }.to raise_error(Crm::Ai::MediaError, 'audio_too_big')
    expect { described_class.new('') }.to raise_error(Crm::Ai::MediaError, 'audio_unreadable')
    expect { described_class.new('<html></html>') }.to raise_error(Crm::Ai::MediaError, 'audio_format')
  end
end
