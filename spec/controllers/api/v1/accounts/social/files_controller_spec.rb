require 'rails_helper'

RSpec.describe 'Social library API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/social/files" }

  def call(method, url = path, user: admin, **params)
    public_send(method, url, params: params, headers: user.create_new_auth_token)
  end

  def asset(name, type = 'image/png')
    Rack::Test::UploadedFile.new(Rails.root.join('spec/assets', name), type)
  end

  def body
    response.parsed_body
  end

  describe 'sending' do
    it 'keeps a photo with its size, its author and its collections' do
      mine = create(:social_media_collection, account: account)
      other = create(:social_media_collection)

      call(:post, file: asset('avatar.png'), width: 1, collection_ids: [mine.id, other.id])

      expect(response).to have_http_status(:created)
      file = account.social_media_files.sole
      size = file.file.blob.open { |io| Vips::Image.new_from_file(io.path).size }
      expect(body['payload']).to include('id' => file.id, 'name' => 'avatar.png', 'kind' => 'image', 'width' => size.first, 'height' => size.last,
                                         'created_by' => admin.available_name, 'collection_ids' => [mine.id])
      expect(body['payload']['thumbnail_url']).to be_present
    end

    it 'keeps a video with what the browser measured' do
      call(:post, file: asset('sample.mp4', 'video/mp4'), width: 1080, height: 1920, duration_ms: 12_000)

      expect(body['payload']).to include('kind' => 'video', 'width' => 1080, 'height' => 1920, 'duration_ms' => 12_000, 'thumbnail_url' => nil)
    end

    it 'refuses what is not a photo or a video, whatever the name says' do
      upload = Rack::Test::UploadedFile.new(StringIO.new('<html></html>'), 'image/png', true, original_filename: 'foto.png')

      expect { call(:post, file: upload) }.not_to change(ActiveStorage::Blob, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['error']).to eq(I18n.t('social.library.errors.file_type'))
      expect(account.social_media_files).to be_empty
    end

    it 'refuses what passed the limit, what cannot be opened and what did not come' do
      stub_const('Social::Upload::MAX_IMAGE_SIZE', 1)
      call(:post, file: asset('avatar.png'))
      expect(response).to have_http_status(:unprocessable_entity)

      stub_const('Social::Upload::MAX_IMAGE_SIZE', 1.megabyte)
      broken = Rack::Test::UploadedFile.new(StringIO.new("\x89PNG\r\n\x1A\n".b), 'image/png', true, original_filename: 'foto.png')
      call(:post, file: broken)
      expect(body['error']).to eq(I18n.t('social.library.errors.image_unreadable'))

      call(:post)
      expect(body['error']).to eq(I18n.t('social.library.errors.file_missing'))
    end
  end

  describe 'reading' do
    it 'finds by name, kind and collection' do
      photo = create(:social_media_file, account: account, name: 'Verão 100%.png')
      video = create(:social_media_file, account: account, name: 'Loja.mp4', kind: 'video')
      collection = create(:social_media_collection, account: account, files: [video])
      create(:social_media_file)

      { {} => [video, photo], { q: '100%' } => [photo], { q: '%' } => [photo], { kind: 'video' } => [video],
        { collection_id: collection.id } => [video] }.each do |filters, files|
        call(:get, **filters)
        expect(body['payload'].pluck('id')).to eq(files.map(&:id))
        expect(body['meta']['total']).to eq(files.size)
      end
      expect(body['meta']['limits']).to include('image', 'video')
    end
  end

  describe 'changing' do
    let(:file) { create(:social_media_file, account: account) }
    let(:collection) { create(:social_media_collection, account: account) }

    it 'renames without touching the collections, and changes the collections' do
      file.collections << collection

      call(:patch, "#{path}/#{file.id}", name: 'Vitrine')
      expect(body['payload']).to include('name' => 'Vitrine', 'collection_ids' => [collection.id])

      call(:patch, "#{path}/#{file.id}", collection_ids: [''])
      expect(body['payload']).to include('name' => 'Vitrine', 'collection_ids' => [])
    end

    it 'refuses an empty name and a long one, in the language of the account' do
      account.update!(locale: 'pt_BR')

      { ' ' => 'Informe um nome para o arquivo.', 'a' * 256 => 'O nome pode ter até 255 caracteres.' }.each do |name, reason|
        call(:patch, "#{path}/#{file.id}", name: name)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(body).to eq('error' => reason)
      end
    end

    it 'deletes the file with its bytes, and never one of another account' do
      file.collections << collection
      call(:delete, "#{path}/#{create(:social_media_file).id}")
      expect(response).to have_http_status(:not_found)

      expect { call(:delete, "#{path}/#{file.id}") }.to have_enqueued_job(ActiveStorage::PurgeJob)
      expect(response).to have_http_status(:no_content)
      expect(collection.files.reload).to be_empty
    end
  end

  describe 'in a post' do
    let(:file) { create(:social_media_file, account: account) }
    let!(:publication) { create(:social_publication, account: account, media: [file], status: 'scheduled', scheduled_at: 1.day.from_now) }

    it 'is not deleted before the post goes out, and says where it is' do
      call(:delete, "#{path}/#{file.id}")
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['error']).to eq(I18n.t('social.library.errors.file_in_use', count: 1))

      call(:get, "#{path}/#{file.id}/uses")
      expect(body['payload'].sole).to include('id' => publication.id, 'status' => 'scheduled', 'networks' => [])

      publication.failed!
      call(:delete, "#{path}/#{file.id}")
      expect(response).to have_http_status(:unprocessable_entity)

      publication.published!
      call(:delete, "#{path}/#{file.id}")
      expect(response).to have_http_status(:no_content)
      expect(publication.reload.files).to be_empty
    end

    it 'says only the posts of the networks the person works with' do
      agent = create(:user, account: account, role: :agent)
      role = create(:custom_role, account: account, permissions: %w[conversation_manage social_manage])
      agent.account_users.first.update!(custom_role: role)
      inbox = create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox
      hidden = create(:social_publication, account: account, media: [file], inboxes: [inbox])

      call(:get, "#{path}/#{file.id}/uses", user: agent)
      expect(body['payload'].pluck('id')).to eq([publication.id])
      create(:inbox_member, inbox: inbox, user: agent)
      call(:get, "#{path}/#{file.id}/uses", user: agent)
      expect(body['payload'].pluck('id')).to eq([hidden.id, publication.id])
    end
  end

  describe 'who may' do
    let(:agent) { create(:user, account: account, role: :agent) }

    it 'is for administrators and the roles that allow it' do
      call(:get, user: agent)
      expect(response).to have_http_status(:unauthorized)

      role = create(:custom_role, account: account, permissions: %w[conversation_manage social_manage])
      agent.account_users.first.update!(custom_role: role)
      call(:get, user: agent)
      expect(response).to have_http_status(:ok)
    end

    it 'is closed without the modules' do
      allow(AccountModules).to receive(:enabled?).and_call_original
      allow(AccountModules).to receive(:enabled?).with(account, a_string_matching(/\Achannel_(instagram|facebook)\z/)).and_return(false)

      call(:get)
      expect(response).to have_http_status(:forbidden)
    end
  end
end
