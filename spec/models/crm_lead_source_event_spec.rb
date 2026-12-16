require 'rails_helper'

RSpec.describe CrmLeadSourceEvent do
  describe '.hash_ip' do
    it 'keeps a 64 character keyed hash, never the address' do
      digest = described_class.hash_ip('203.0.113.9')

      expect(digest).to match(/\A\h{64}\z/)
      expect(digest).not_to include('203')
      expect(digest).to eq(described_class.hash_ip('203.0.113.9'))
      expect(described_class.hash_ip(nil)).to be_nil
    end
  end

  describe '.excerpt' do
    it 'filters secrets and cuts long strings' do
      excerpt = described_class.excerpt('nome' => 'Maria', 'password' => 'x', 'bio' => 'a' * 2000)

      expect(excerpt['nome']).to eq('Maria')
      expect(excerpt['password']).to eq('[FILTERED]')
      expect(excerpt['bio'].length).to eq(described_class::EXCERPT_MAX_STRING)
    end

    it 'stays under 8 KB for big payloads' do
      payload = (1..200).to_h { |index| ["campo_#{index}", 'b' * 400] }

      excerpt = described_class.excerpt(payload)

      expect(excerpt.to_json.bytesize).to be <= described_class::EXCERPT_MAX_BYTES
      expect(excerpt).to include('campo_1')
    end

    it 'caps the nesting' do
      excerpt = described_class.excerpt('a' => { 'b' => { 'c' => { 'd' => { 'e' => 'fundo' } } } })

      expect(excerpt.dig('a', 'b', 'c', 'd')).to eq('…')
    end
  end

  describe 'status' do
    it 'knows accepted, rejected and test deliveries' do
      expect(described_class.statuses.keys).to eq(%w[accepted rejected test])
    end
  end
end
