require 'rails_helper'

RSpec.describe WebhookAudits::FormParams do
  describe '.body' do
    it 'keeps form fields and only the name, type and size of files' do
      file = Rack::Test::UploadedFile.new(StringIO.new('fixture-file'), 'image/png', original_filename: 'photo.png')

      body = described_class.body({ 'text' => 'oi', 'token' => 'fixture-token', 'attachment' => file },
                                  content_type: 'multipart/form-data')

      expect(JSON.parse(body['text'])).to eq('text' => 'oi', 'token' => '[FILTRADO]',
                                             'attachment' => { 'filename' => 'photo.png', 'content_type' => 'image/png', 'size' => 12 })
    end
  end
end
