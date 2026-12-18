require 'rails_helper'

RSpec.describe Contacts::PhoneLookupService do
  let(:account) { create(:account) }

  def lookup(phone_number)
    described_class.new(account: account, phone_number: phone_number)
  end

  describe '#phone_numbers' do
    it 'gives a Brazilian mobile with and without the ninth digit, the exact one first' do
      expect(lookup('+5521980000000').phone_numbers).to eq(['+5521980000000', '+552180000000'])
      expect(lookup('552180000000').phone_numbers).to eq(['+552180000000', '+5521980000000'])
    end

    it 'keeps landlines and other countries as they are' do
      expect(lookup('+552130000000').phone_numbers).to eq(['+552130000000'])
      expect(lookup('+351912345678').phone_numbers).to eq(['+351912345678'])
    end

    it 'is empty for text that is not a whole phone' do
      ['Maria', '2190', nil].each { |text| expect(lookup(text).phone_numbers).to eq([]) }
    end
  end

  describe '#perform' do
    let!(:without_ninth_digit) { create(:contact, account: account, phone_number: '+552180000000') }

    before { create(:contact, phone_number: '+5521980000000') }

    it 'finds the equivalent number, only in the account' do
      expect(lookup('+5521980000000').perform).to eq(without_ninth_digit)
    end

    it 'prefers the exact number' do
      exact = create(:contact, account: account, phone_number: '+5521980000000')

      expect(lookup('+5521980000000').perform).to eq(exact)
    end
  end

  describe '#perform_with_lock' do
    it 'uses one lock for the equivalent numbers' do
      keys = []
      allow(ActiveRecord::Base).to receive(:sanitize_sql_array).and_wrap_original do |original, statement|
        keys << statement.last if statement.first.include?('pg_advisory_xact_lock')
        original.call(statement)
      end

      %w[+5521980000000 +552180000000].each { |phone_number| lookup(phone_number).perform_with_lock }

      expect(keys).to eq(["contact_phone:#{account.id}:+552180000000"] * 2)
    end
  end
end
