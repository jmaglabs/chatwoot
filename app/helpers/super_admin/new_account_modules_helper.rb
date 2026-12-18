# Links to Super Admin > Settings > New account resources, in the settings sidebar and overview.
module SuperAdmin::NewAccountModulesHelper
  NEW_ACCOUNT_MODULES_ICON = 'i-lucide-list-checks'.freeze

  def new_account_modules_nav_item
    { label: t('super_admin.new_account_modules.menu'), url: super_admin_new_account_modules_path, icon: NEW_ACCOUNT_MODULES_ICON,
      active: controller_name == 'new_account_modules' }
  end

  def new_account_modules_overview_card
    { 'name' => t('super_admin.new_account_modules.menu'), 'description' => t('super_admin.new_account_modules.card'),
      'icon' => NEW_ACCOUNT_MODULES_ICON }
  end
end
