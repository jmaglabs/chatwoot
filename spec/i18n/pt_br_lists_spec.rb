require 'rails_helper'

RSpec.describe 'Lists of names in Portuguese' do # rubocop:disable RSpec/DescribeClass
  it 'joins them with "e"' do
    I18n.with_locale(:pt_BR) do
      expect([%w[Ana Bia].to_sentence, %w[Ana Bia Caio].to_sentence]).to eq(['Ana e Bia', 'Ana, Bia e Caio'])
    end
  end
end
