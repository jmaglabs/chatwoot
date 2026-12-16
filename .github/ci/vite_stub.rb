# Usado só no CI (rspec -r ./.github/ci/vite_stub.rb).
# Evita o build do Vite durante os testes: só as tags de assets viram texto vazio;
# o resto das views é renderizado de verdade.
module CiViteStub
  %i[vite_javascript_tag vite_stylesheet_tag vite_typescript_tag vite_client_tag vite_react_refresh_tag vite_asset_path vite_image_tag
     vite_image_path vite_asset_url].each do |m|
    define_method(m) { |*_a, **_k| m.to_s.end_with?('path', 'url') ? '/stub.asset' : ''.html_safe }
  end
end
RSpec.configure { |c| c.before(:suite) { ActiveSupport.on_load(:action_view) { prepend CiViteStub } } }
