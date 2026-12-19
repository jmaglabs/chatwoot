require 'rails_helper'
require 'rake'

# Every route is in the API reference (/api-reference) or in swagger/routes_registry.yml with a reason.
# See swagger/README.md for what to do when this spec fails.
RSpec.describe 'API reference coverage', type: :request do
  registry = YAML.safe_load(Rails.root.join('swagger/routes_registry.yml').read)
  entries = registry.values.flatten

  let(:by_signature) { ApiReference::Routes.all }
  # PUT and PATCH of the same action are one route.
  let(:aliases) { by_signature.keys.grep(/\APUT /).index_with { |put| put.sub('PUT', 'PATCH') }.select { |put, patch| same_action?(put, patch) } }
  let(:routes) { by_signature.except(*aliases.keys) }
  let(:documented) do
    JSON.parse(Rails.root.join('swagger/swagger.json').read)['paths'].flat_map do |path, item|
      item.slice(*ApiReference::Document::METHODS).keys.map { |verb| canonical(ApiReference::Routes.signature(verb, path)) }
    end
  end
  let(:listed) { entries.flat_map { |entry| entry['routes'] || [] }.map { |route| canonical(ApiReference::Routes.signature(*route.split)) } }
  let(:areas) { entries.flat_map { |entry| entry['areas'] || [] } }

  def same_action?(put, patch)
    by_signature[patch]&.slice(:controller, :action) == by_signature[put].slice(:controller, :action)
  end

  def canonical(signature)
    aliases.fetch(signature, signature)
  end

  def in_area?(signature)
    path = by_signature[signature][:route].split.last
    areas.any? { |area| path.match?(/\A#{Regexp.escape(area).gsub('\*', '.*')}\z/) }
  end

  it 'has every route documented in swagger/ or listed in swagger/routes_registry.yml' do
    missing = routes.keys.reject { |signature| documented.include?(signature) || listed.include?(signature) || in_area?(signature) }

    expect(missing.map { |signature| by_signature[signature][:route] }).to eq([])
  end

  it 'lists in the registry only routes that exist, once, and not in the reference' do
    expect(listed - routes.keys).to eq([])
    expect(listed.tally.select { |_, times| times > 1 }.keys).to eq([])
    expect(listed & documented).to eq([])
  end

  it 'gives a reason for every entry and uses * only for whole areas' do
    expect(registry.keys - %w[internal webhook original pending]).to eq([])
    expect(entries.pluck('reason')).to all(be_present)
    expect(entries.flat_map { |entry| entry['routes'] || [] }).to all(match(%r{\A(GET|POST|PUT|PATCH|DELETE) /[^*]*\z}))
  end

  it 'keeps the areas of the administrators of the installation and of the webhooks out of the reference' do
    published = documented.map { |signature| signature.split.last }

    expect(published.grep(%r{\A/(super_admin|webhooks|twilio|rails|auth|installation)\b})).to eq([])
    expect(published.grep(/secret|regenerate_token|reset_access_token|provider_keys/)).to eq([])
  end

  it 'has swagger.json up to date (if not, run: bundle exec rails swagger:build)' do
    Rake.application.rake_require('tasks/swagger', [Rails.root.join('lib').to_s])
    built = Dir.chdir(Rails.root.join('swagger')) { SwaggerTaskActions.build_document(logging: false) }

    expect(JSON.parse(Rails.root.join('swagger/swagger.json').read) == JSON.parse(built.to_json)).to be(true)
  end
end
