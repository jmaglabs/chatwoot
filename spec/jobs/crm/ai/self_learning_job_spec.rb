require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearningJob do
  include ActiveJob::TestHelper

  it 'queues a run only for accounts with self-learning and the CRM AI on' do
    on = create(:crm_ai_setting, :active, self_learning_enabled: true)
    create(:crm_ai_setting, :active, self_learning_enabled: false)
    create(:crm_ai_setting, self_learning_enabled: true)

    expect { described_class.perform_now }.to have_enqueued_job(Crm::Ai::SelfLearningAccountJob).with(on.account_id).exactly(:once)
  end
end
