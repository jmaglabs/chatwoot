require 'rails_helper'

RSpec.describe ConversationExports::ExpireJob do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account) }

  def completed_export(expires_at:)
    export = conversation.exports.create!(account: account, user: agent)
    export.file.attach(io: StringIO.new('%PDF-1.4 teste'), filename: export.filename, content_type: 'application/pdf')
    export.update!(status: :completed, file_sha256: 'a' * 64, content_sha256: 'b' * 64, expires_at: expires_at)
    export
  end

  it 'removes the file of exports past their date and keeps the record' do
    old = completed_export(expires_at: 1.minute.ago)
    fresh = completed_export(expires_at: 1.day.from_now)

    described_class.perform_now

    expect(old.reload).to be_expired
    expect(old.file).not_to be_attached
    expect(old.file_sha256).to eq('a' * 64)
    expect(fresh.reload).to be_completed
    expect(fresh.file).to be_attached
  end
end
