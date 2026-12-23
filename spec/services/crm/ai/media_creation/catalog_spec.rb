# frozen_string_literal: true

require 'rails_helper'

# The lists are faked with WebMock: invented models and prices, no call to OpenRouter.
RSpec.describe Crm::Ai::MediaCreation::Catalog do
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:images_url) { 'https://openrouter.ai/api/v1/images/models' }
  let(:videos_url) { 'https://openrouter.ai/api/v1/videos/models' }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before { allow(Rails).to receive(:cache).and_return(cache) }

  def stub_list(url, items, status: 200)
    stub_request(:get, url).to_return(status: status, body: { data: items }.to_json)
  end

  it 'lists the image models with the shapes they take, sending no key' do
    request = stub_list(images_url, [
                          { id: 'acme/pintor', name: 'Acme Pintor', supported_parameters: %w[aspect_ratio output_format] },
                          { id: 'acme/simples', name: '', supported_parameters: [] },
                          { id: 'bad id', name: 'Inválido' }
                        ])

    models = described_class.images

    expect(models.map(&:to_h)).to eq([
                                       { id: 'acme/pintor', name: 'Acme Pintor', shapes: %w[square landscape portrait], output_format: true },
                                       { id: 'acme/simples', name: 'acme/simples', shapes: nil, output_format: false }
                                     ])
    expect(described_class.image('acme/pintor').output_format).to be(true)
    expect(described_class.image('acme/outro')).to be_nil
    expect(request.with { |req| !req.headers.key?('Authorization') }).to have_been_made.once
  end

  it 'keeps only the video models made from a text, with lengths and a price per second' do
    stub_list(videos_url, [
                { id: 'acme/filme', name: 'Acme Filme', supported_durations: [8, 4, 0], supported_aspect_ratios: %w[16:9 9:16 4:3],
                  supported_tasks: %w[generate edit],
                  pricing_skus: { duration_seconds_with_audio: '0.40', duration_seconds_without_audio: '0.20', image_input: '5' } },
                { id: 'acme/sem-preco', supported_durations: [4], pricing_skus: {} },
                { id: 'acme/so-edita', supported_durations: [4], supported_tasks: %w[edit], pricing_skus: { duration_seconds: '0.1' } },
                { id: 'acme/sem-duracao', supported_durations: [], pricing_skus: { duration_seconds: '0.1' } }
              ])

    video = described_class.video('acme/filme')

    expect(described_class.videos.map(&:id)).to eq(['acme/filme'])
    expect(video.to_h).to eq(id: 'acme/filme', name: 'Acme Filme', shapes: %w[landscape portrait], durations: [4, 8],
                             price_per_second: 0.2, max_price_per_second: 0.4)
    expect(video.seconds).to eq(4)
  end

  it 'keeps the last good list when OpenRouter does not answer, and an empty one before any' do
    stub_list(images_url, [], status: 503)
    expect(described_class.images).to eq([])

    cache.clear
    stub_list(images_url, [{ id: 'acme/pintor', name: 'Acme Pintor' }])
    expect(described_class.images.map(&:id)).to eq(['acme/pintor'])

    cache.delete(described_class::CACHE_KEYS[:image])
    stub_request(:get, images_url).to_return(status: 500)
    expect(described_class.images.map(&:id)).to eq(['acme/pintor'])
  end
end
