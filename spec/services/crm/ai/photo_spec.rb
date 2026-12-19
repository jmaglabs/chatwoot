# frozen_string_literal: true

require 'rails_helper'
require 'vips'

RSpec.describe Crm::Ai::Photo do
  def image(width, height, format: '.png', alpha: false)
    picture = Vips::Image.black(width, height, bands: 3).copy(interpretation: :srgb)
    picture = picture.bandjoin(0) if alpha
    picture.write_to_buffer(format)
  end

  it 'becomes a JPEG of at most 1568 pixels' do
    photo = described_class.from(image(4_000, 2_000))

    expect(photo.bytes).to start_with("\xFF\xD8\xFF".b)
    expect([photo.width, photo.height]).to eq([1_568, 784])
    expect(photo.attachment.mime_type).to eq('image/jpeg')
    expect(photo.estimated_tokens).to eq(2_352)
  end

  it 'keeps the size of a small one, and what was transparent becomes white' do
    photo = described_class.from(image(40, 20, alpha: true))

    expect([photo.width, photo.height]).to eq([40, 20])
    expect(Vips::Image.new_from_buffer(photo.bytes, '').avg).to be > 250
  end

  it 'takes WebP and GIF, and reads again what it made' do
    photo = described_class.from(image(30, 30, format: '.webp'))

    expect(described_class.ready(photo.bytes)).to have_attributes(width: 30, height: 30, bytes: photo.bytes)
    expect(described_class.from(KnowledgeFileHelpers::PNG).width).to eq(1)
  end

  it 'says why it cannot be read' do
    expect { described_class.check_size!(16.megabytes) }.to raise_error(Crm::Ai::MediaError, 'photo_too_big')
    expect { described_class.from(image(20_000, 5_001)) }.to raise_error(Crm::Ai::MediaError, 'photo_too_big')
    expect { described_class.from('%PDF-1.4') }.to raise_error(Crm::Ai::MediaError, 'photo_format')
    expect { described_class.from("\x89PNG\r\n\x1A\nbroken".b) }.to raise_error(Crm::Ai::MediaError, 'photo_unreadable')
    expect { described_class.from(nil) }.to raise_error(Crm::Ai::MediaError, 'photo_unreadable')
  end
end
