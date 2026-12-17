require 'rails_helper'

RSpec.describe MetaCapi::Alert do
  let(:connection) { create(:crm_meta_connection, :configured) }

  it 'e-mails the admins once a day for the same alert' do
    expect { described_class.notify(connection, 'send_failed', 'Invalid parameter') }
      .to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)
    expect { described_class.notify(connection, 'send_failed', 'Invalid parameter') }
      .not_to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)

    expect(connection.reload).to have_attributes(alert_kind: 'send_failed', alert_message: 'Invalid parameter')
  end

  it 'sends a different alert right away' do
    described_class.notify(connection, 'send_failed')

    expect { described_class.notify(connection, 'token_invalid') }
      .to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)
  end

  it 'clears only the given kinds' do
    described_class.notify(connection, 'silence')

    described_class.resolve(connection, ['token_invalid'])
    expect(connection.reload.alert_kind).to eq('silence')

    described_class.resolve(connection)
    expect(connection.reload.alert_kind).to be_nil
  end
end
