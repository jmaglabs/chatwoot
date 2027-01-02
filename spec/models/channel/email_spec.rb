# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join 'spec/models/concerns/reauthorizable_shared.rb'

RSpec.describe Channel::Email do
  let(:channel) { create(:channel_email) }

  describe 'concerns' do
    it_behaves_like 'reauthorizable'

    context 'when prompt_reauthorization!' do
      it 'calls channel notifier mail for email' do
        admin_mailer = double
        mailer_double = double
        expect(AdministratorNotifications::ChannelNotificationsMailer).to receive(:with).and_return(admin_mailer)
        expect(admin_mailer).to receive(:email_disconnect).with(channel.inbox).and_return(mailer_double)
        expect(mailer_double).to receive(:deliver_later)
        channel.prompt_reauthorization!
      end
    end
  end

  describe 'a fetch that waits after failed attempts' do
    let(:channel) { create(:channel_email, :imap_email) }

    before { Webmail::SyncStatus.record_failure(channel.inbox, 'auth') }
    after { Webmail::SyncStatus.clear(channel.inbox) }

    it 'tries again right away when the IMAP settings change' do
      expect { channel.update!(imap_password: 'new-password') }
        .to change { Webmail::SyncStatus.backing_off?(channel.inbox) }.from(true).to(false)
    end

    it 'tries again right away when the account is connected again' do
      expect { channel.update!(provider_config: { access_token: 'new-token' }) }
        .to change { Webmail::SyncStatus.backing_off?(channel.inbox) }.from(true).to(false)
    end

    it 'keeps waiting when something else changes' do
      expect { channel.update!(smtp_address: 'smtp.example.com') }
        .not_to(change { Webmail::SyncStatus.backing_off?(channel.inbox) })
    end
  end

  it 'has a valid name' do
    expect(channel.name).to eq('Email')
  end

  context 'when microsoft?' do
    it 'returns false' do
      expect(channel.microsoft?).to be(false)
    end

    it 'returns true' do
      channel.provider = 'microsoft'
      expect(channel.microsoft?).to be(true)
    end
  end

  context 'when google?' do
    it 'returns false' do
      expect(channel.google?).to be(false)
    end

    it 'returns true' do
      channel.provider = 'google'
      expect(channel.google?).to be(true)
    end
  end
end
