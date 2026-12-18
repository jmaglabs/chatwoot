require 'rails_helper'

RSpec.describe Whatsapp::BusinessProfiles::UpdateService do
  let(:token) { 'EAAfaketoken1234567890' }
  let(:config) { { 'api_key' => token, 'phone_number_id' => 'fake-phone-id', 'business_account_id' => 'fake-waba-id' } }
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:graph) { 'https://graph.facebook.com/v24.0' }
  let(:profile_url) { "#{graph}/fake-phone-id/whatsapp_business_profile" }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:profile) { { 'about' => 'New about', 'websites' => ['https://example.com'] } }
  let(:picture) { upload('avatar.png', 'image/png') }

  before do
    allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(instance_double(Whatsapp::WebhookSetupService, perform: true))
    channel.update_column(:provider_config, config) # rubocop:disable Rails/SkipsModelValidations
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('WHATSAPP_API_VERSION', anything).and_return('v22.0')
    stub_request(:get, /#{Regexp.escape(profile_url)}/).to_return { { status: 200, body: { data: [profile] }.to_json, headers: json } }
  end

  def upload(name, type)
    Rack::Test::UploadedFile.new(Rails.root.join('spec/assets', name), type)
  end

  def file_with(content, name, type)
    file = Tempfile.new(['picture', File.extname(name)], binmode: true)
    file.write(content)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, type, true, original_filename: name)
  end

  def stub_save(fields, status: 200, body: { success: true })
    stub_request(:post, profile_url)
      .with(body: { messaging_product: 'whatsapp', **fields }.to_json, headers: { 'Authorization' => "Bearer #{token}" })
      .to_return(status: status, body: body.to_json, headers: json)
  end

  def stub_debug_token(body = { data: { app_id: '1234567' } }, status: 200)
    stub_request(:get, "#{graph}/debug_token").with(query: { input_token: token })
                                              .to_return(status: status, body: body.to_json, headers: json)
  end

  def stub_session(app_id: '1234567', status: 200, body: { id: 'upload:fake-session?sig=abc' })
    stub_request(:post, "#{graph}/#{app_id}/uploads")
      .with(query: { file_name: 'profile.png', file_length: picture.size, file_type: 'image/png' }, headers: { 'Authorization' => "OAuth #{token}" })
      .to_return(status: status, body: body.to_json, headers: json)
  end

  def stub_file(status: 200, body: { h: 'fake-handle' })
    stub_request(:post, "#{graph}/upload:fake-session?sig=abc")
      .with(body: Rails.root.join('spec/assets/avatar.png').binread, headers: { 'Authorization' => "OAuth #{token}", 'file_offset' => '0' })
      .to_return(status: status, body: body.to_json, headers: json)
  end

  def perform(fields = {}, picture: nil)
    described_class.new(channel, fields, picture: picture).perform
  end

  def refused(message, **extra)
    { error: { code: 100, message: message, **extra } }
  end

  describe 'texts' do
    it 'sends only the changed fields, in one request, and returns the profile read again' do
      save = stub_save({ about: 'New about', websites: ['https://example.com'] })

      result = perform({ about: ' New about ', websites: ['https://example.com', ' '], phone_number_id: 'other' })

      expect(result).to eq(saved: %w[about websites], failed: [], business_profile: profile)
      expect(save).to have_been_requested.once
      expect(a_request(:post, /graph/)).to have_been_made.once
    end

    it 'clears a field only when it comes empty' do
      profile.delete('websites')
      save = stub_save({ description: '', websites: [] })

      expect(perform({ description: '', websites: [''] })).to include(saved: %w[description websites], failed: [])
      expect(save).to have_been_requested.once
    end

    it 'says when Meta accepted the request but kept the field filled in' do
      stub_save({ about: '', email: 'a@example.com' })

      result = perform({ about: '', email: 'a@example.com' })

      expect(result[:saved]).to eq(['email'])
      expect(result[:failed]).to eq([{ field: 'about', message: I18n.t('whatsapp_business_profile.errors.not_cleared') }])
    end

    it 'keeps the valid fields when the address or the category cannot be sent' do
      save = stub_save({ about: 'New about' })

      result = perform({ about: 'New about', address: 'a' * 257, vertical: 'UNDEFINED' })

      expect(result[:saved]).to eq(['about'])
      expect(result[:failed]).to eq(
        [{ field: 'address', message: I18n.t('whatsapp_business_profile.errors.address_too_long', count: 256) },
         { field: 'vertical', message: I18n.t('whatsapp_business_profile.errors.invalid_vertical') }]
      )
      expect(save).to have_been_requested.once
    end

    it 'sends one field at a time when Meta refuses the group, and names only the bad one' do
      stub_save({ about: 'long', email: 'a@example.com' }, status: 400, body: refused('Param about must be at most 139 characters long'))
      stub_save({ about: 'long' }, status: 400, body: refused('Param about must be at most 139 characters long'))
      stub_save({ email: 'a@example.com' })

      result = perform({ about: 'long', email: 'a@example.com' })

      expect(result[:saved]).to eq(['email'])
      expect(result[:failed]).to eq([{ field: 'about', message: I18n.t('whatsapp_business_profile.errors.too_long', count: '139') }])
    end

    it 'shows the reason Meta writes for people, never the technical text or the token' do
      stub_save({ email: 'x' }, status: 400, body: refused("(#100) bad #{token}", error_user_msg: "Invalid e-mail. #{token}"))
      stub_save({ about: 'x' }, status: 400, body: refused("(#100) bad #{token}"))
      allow(Rails.logger).to receive(:warn)

      expect(perform({ email: 'x' })[:failed].first[:message])
        .to eq(I18n.t('whatsapp_business_profile.errors.refused_with_reason', reason: 'Invalid e-mail.'))
      expect(perform({ about: 'x' })[:failed].first[:message]).to eq(I18n.t('whatsapp_business_profile.errors.refused'))
      expect(Rails.logger).to have_received(:warn).with(/update_profile failed .*\[FILTERED\]/).twice
      expect(Rails.logger).not_to have_received(:warn).with(/#{token}/)
    end

    it 'does not repeat the request when the problem is the token, and marks the inbox' do
      save = stub_save({ about: 'a', email: 'b' }, status: 401, body: { error: { code: 190, message: 'expired' } })

      result = perform({ about: 'a', email: 'b' })

      expect(save).to have_been_requested.once
      expect(result[:saved]).to be_empty
      expect(result[:failed].pluck(:field)).to eq(%w[about email])
      expect(result[:failed].first[:message])
        .to eq(I18n.t('whatsapp_meta_errors.token_expired', inbox: channel.inbox.name))
      expect(channel.reload.meta_token_rejected?).to be(true)
    end

    it 'tells a network failure' do
      stub_request(:post, profile_url).to_timeout

      expect(perform({ about: 'a' })[:failed]).to eq([{ field: 'about', message: I18n.t('whatsapp_meta_errors.network') }])
    end
  end

  describe 'picture' do
    it 'finds the app of the token, uploads the file and saves the handle' do
      stub_debug_token
      session = stub_session
      file = stub_file
      save = stub_save({ profile_picture_handle: 'fake-handle' })

      expect(perform(picture: picture)).to eq(saved: ['picture'], failed: [], business_profile: profile)
      expect([session, file, save]).to all(have_been_requested.once)
    end

    it 'uses the app of the installation for an Embedded Signup inbox' do
      channel.update_column(:provider_config, config.merge('source' => 'embedded_signup')) # rubocop:disable Rails/SkipsModelValidations
      allow(GlobalConfigService).to receive(:load).with('WHATSAPP_APP_ID', '').and_return('7654321')
      session = stub_session(app_id: '7654321')
      stub_file
      stub_save({ profile_picture_handle: 'fake-handle' })

      expect(perform(picture: picture)[:saved]).to eq(['picture'])
      expect(session).to have_been_requested.once
    end

    it 'asks the app node when the token cannot inspect itself' do
      stub_debug_token({ error: { code: 100, message: 'no' } }, status: 400)
      stub_request(:get, "#{graph}/app?fields=id").to_return(status: 200, body: { id: '1234567' }.to_json, headers: json)
      stub_session
      stub_file
      stub_save({ profile_picture_handle: 'fake-handle' })

      expect(perform(picture: picture)[:saved]).to eq(['picture'])
    end

    it 'explains when no app is found' do
      stub_debug_token({ data: {} })
      stub_request(:get, "#{graph}/app?fields=id").to_return(status: 400, body: {}.to_json, headers: json)

      expect(perform(picture: picture)[:failed])
        .to eq([{ field: 'picture', message: I18n.t('whatsapp_business_profile.errors.picture_app_missing') }])
    end

    it 'keeps the texts when the upload fails, without marking the token as refused' do
      stub_save({ about: 'New about' })
      stub_debug_token
      stub_session(status: 401, body: { error: { code: 190, message: 'not a user token' } })

      result = perform({ about: 'New about' }, picture: picture)

      expect(result[:saved]).to eq(['about'])
      expect(result[:failed].pluck(:field)).to eq(['picture'])
      expect(channel.reload.meta_token_rejected?).to be(false)
    end

    it 'sends the picture when a text fails' do
      stub_save({ about: 'x' }, status: 400, body: refused('bad'))
      stub_debug_token
      stub_session
      stub_file
      stub_save({ profile_picture_handle: 'fake-handle' })

      result = perform({ about: 'x' }, picture: picture)

      expect(result[:saved]).to eq(['picture'])
      expect(result[:failed].pluck(:field)).to eq(['about'])
    end

    it 'says the photo was refused when Meta does not accept the file' do
      stub_debug_token
      stub_session
      stub_file(status: 400, body: refused('bad image'))

      expect(perform(picture: picture)[:failed])
        .to eq([{ field: 'picture', message: I18n.t('whatsapp_business_profile.errors.picture_upload') }])
    end

    it 'checks the real type of the file, not its name, and the size, before any request' do
      fake = file_with('<html>not an image</html>', 'photo.png', 'image/png')
      gif = file_with("GIF89a#{'0' * 20}", 'photo.jpg', 'image/jpeg')
      big = file_with("\x89PNG\r\n\x1A\n".b + ('0' * 5.megabytes), 'photo.png', 'image/png')

      expect(perform(picture: fake)[:failed].first[:message]).to eq(I18n.t('whatsapp_business_profile.errors.picture_type'))
      expect(perform(picture: gif)[:failed].first[:message]).to eq(I18n.t('whatsapp_business_profile.errors.picture_type'))
      expect(perform(picture: 'text')[:failed].first[:message]).to eq(I18n.t('whatsapp_business_profile.errors.picture_type'))
      expect(perform(picture: big)[:failed].first[:message]).to eq(I18n.t('whatsapp_business_profile.errors.picture_size', count: 5))
      expect(a_request(:post, /graph/)).not_to have_been_made
    end
  end
end
