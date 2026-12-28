require 'rails_helper'

RSpec.describe Social::Publishing::MediaUrl do
  let(:file) { create(:social_media_file, width: 400, height: 400) }

  # Size and format of what the network would download.
  def picture(format = 'original', instagram: true)
    sent = nil
    allow_any_instance_of(ActiveStorage::VariantWithRecord).to receive(:url).and_wrap_original do |url, **options| # rubocop:disable RSpec/AnyInstance
      sent = url.receiver.image.blob
      url.call(**options)
    end
    expect(described_class.new(file, format, instagram: instagram).perform).to start_with('http')
    [Vips::Image.new_from_buffer(sent.download, '').size, sent.content_type]
  end

  def shape(width, height)
    png = Vips::Image.black(width, height, bands: 3).write_to_buffer('.png')
    file.file.attach(io: StringIO.new(png), filename: 'foto.png', content_type: 'image/png')
    file.update!(width: width, height: height)
  end

  it 'sends photos as JPEG, whole when the network takes their shape' do
    shape(400, 400)
    expect(picture).to eq([[400, 400], 'image/jpeg'])
  end

  it 'cuts as the person chose' do
    shape(1200, 1600)
    expect(picture('square').first).to eq([1080, 1080])
    expect(picture('portrait', instagram: false).first).to eq([1080, 1350])
  end

  it 'gives Instagram the nearest shape it takes, and Facebook the whole photo' do
    shape(300, 900)
    expect(picture.first).to eq([1080, 1350])
    expect(picture(instagram: false).first).to eq([300, 900])
    shape(900, 300)
    expect(picture.first).to eq([1080, 566])
  end

  it 'fits a story to the screen, whole or filling it' do
    shape(400, 400)
    expect(picture('whole').first).to eq([1080, 1920])
    expect(picture('fill', instagram: false).first).to eq([1080, 1920])
  end

  it 'puts a transparent photo on black in a story, as the screen shows, and on white in a post' do
    clear = Vips::Image.black(400, 400, bands: 4).copy(interpretation: :srgb).write_to_buffer('.png')
    corner = lambda do |format|
      file.file.attach(io: StringIO.new(clear), filename: 'logo.png', content_type: 'image/png')
      sent = described_class.new(file, format, instagram: true).send(:photo).processed.image.blob
      Vips::Image.new_from_buffer(sent.download, '').getpoint(0, 0).map(&:round)
    end
    file.update!(width: 400, height: 400)

    expect(corner.call('whole')).to eq([0, 0, 0])
    expect(corner.call('fill')).to eq([0, 0, 0])
    expect(corner.call('original')).to eq([255, 255, 255])
  end

  it 'says when the file is not there any more' do
    file.file.blob.service.delete(file.file.blob.key)
    expect { picture }.to raise_error(Social::Publishing::Failure) { |error| expect(error.kind).to eq('file_missing') }
  end
end
