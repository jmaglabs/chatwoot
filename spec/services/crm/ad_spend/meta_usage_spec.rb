require 'rails_helper'

RSpec.describe Crm::AdSpend::MetaUsage do
  it 'takes the highest share and the longest wait of all the headers' do
    usage = described_class.new(
      'X-App-Usage' => ['{"call_count":12,"total_time":3,"total_cputime":8}'],
      'X-FB-Ads-Insights-Throttle' => ['{"app_id_util_pct":40.5,"acc_id_util_pct":10,"ads_api_access_tier":"standard_access"}'],
      'X-Ad-Account-Usage' => ['{"acc_id_util_pct":81,"reset_time_duration":120}'],
      'X-Business-Use-Case-Usage' => ['{"1":[{"type":"ads_insights","call_count":90,"estimated_time_to_regain_access":7}]}']
    )

    expect(usage.percent).to eq(90)
    expect(usage.wait).to eq(7.minutes)
  end

  it 'is zero without headers or with a broken one' do
    expect(described_class.new(nil)).to have_attributes(percent: 0, wait: 0)
    expect(described_class.new('x-app-usage' => ['oops'])).to have_attributes(percent: 0, wait: 0)
  end
end
