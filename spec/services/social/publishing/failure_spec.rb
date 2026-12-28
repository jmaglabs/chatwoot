require 'rails_helper'

RSpec.describe Social::Publishing::Failure do
  def error(kind = :refused, **values)
    Instagram::GraphClient::Error.new(kind, **values)
  end

  it 'reads the reason in what Meta answered, the most exact first' do
    {
      error(code: 100, subcode: 2_207_009) => 'photo_refused', error(code: 9, subcode: 2_207_042) => 'daily_limit',
      error(code: 506) => 'duplicate', error(code: 1_363_030) => 'video_refused', error(:permission, code: 200) => 'permission',
      error(:disconnected, code: 190) => 'disconnected', error(:rate_limited, code: 32) => 'busy', error(:no_answer) => 'temporary',
      error(http_status: 503) => 'temporary', error(code: 100, http_status: 400) => 'unknown'
    }.each { |cause, kind| expect(described_class.from(cause).kind).to eq(kind) }
  end

  it 'is uncertain only when Meta did not say no' do
    lost = [error(:no_answer), error(http_status: 500), error(code: 2, http_status: 400)]
    refused = [error(code: 100, http_status: 400), error(:permission, code: 200, http_status: 403)]

    expect((lost + refused).select { |cause| described_class.uncertain?(cause) }).to eq(lost)
  end

  it 'has words for every reason, in both languages' do
    %i[en pt_BR].each do |locale|
      texts = I18n.t('social.publications.failures', locale: locale, fallback: false)
      expect(texts.keys.map(&:to_s)).to match_array(described_class::KINDS + ['no_network'])
      expect(texts.values).to all(include(title: be_present, help: be_present))
    end
  end
end
