# Per-account switch "CAPI da Meta" of the Super Admin (Super Admin > account >
# Modules, AccountModules). The CAPI stays off for every account until the
# module list has the meta_capi entry and the Super Admin turns it on for the
# account. Each account still has to turn sending on in its own Meta page
# (CrmMetaConnection#enabled).
module MetaCapi::Gate
  MODULE = 'meta_capi'.freeze

  module_function

  def module_on?(account)
    return false if account.nil?
    return false unless module_defined?

    AccountModules.enabled?(account, MODULE)
  end

  def module_defined?
    defined?(AccountModules::NAMES) && AccountModules::NAMES.include?(MODULE)
  end
end
