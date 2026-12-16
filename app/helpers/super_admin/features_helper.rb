module SuperAdmin::FeaturesHelper
  def self.available_features
    features = YAML.load(ERB.new(Rails.root.join('app/helpers/super_admin/features.yml').read).result).with_indifferent_access
    features.each do |key, attrs|
      attrs[:name] = I18n.t("super_admin.feature_catalog.#{key}.name", default: attrs[:name])
      attrs[:description] = I18n.t("super_admin.feature_catalog.#{key}.description", default: attrs[:description])
    end
  end
end
