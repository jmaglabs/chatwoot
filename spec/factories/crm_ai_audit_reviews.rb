FactoryBot.define do
  factory :crm_ai_audit_review do
    account
    report_date { Date.current }
    subject { association(:conversation, account: account) }
    handled_by { 'human' }
    channel { 'conversation' }
    status { 'rated' }
    score { 8 }
  end
end
