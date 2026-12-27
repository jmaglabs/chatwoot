import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  aiErrorLabel,
  formatKeyDate,
  ownKeyId,
  providerName,
  providerReady,
} from './helpers';

// One saved key on its card (ProviderKeyCard, VoiceKeyCard): what to show of it,
// who uses it and what happens to them if it goes. A provider can have several
// keys: savedKey is one of provider.keys; without it the card speaks of the only
// key of the provider (or of none yet), and with isNew of one more, not saved.
//   names: () => who chose this provider, in the order to show
export const useAccountKey = (props, names) => {
  const { t, locale } = useI18n();
  const name = computed(() => providerName(props.provider.id));
  const hasKey = computed(
    () => !props.isNew && Boolean(props.provider.key_present)
  );
  const shown = computed(() => {
    if (props.isNew) return {};
    return props.savedKey || props.provider;
  });
  // The path of the endpoints: the key, or the provider for its first one.
  const keyId = computed(() => props.savedKey?.id ?? props.provider.id);
  const title = computed(() => shown.value.name || name.value);

  const chain = computed(() => props.accountAi?.chain || []);
  const isInChain = item =>
    item.provider === props.provider.id && item.key_id === props.savedKey?.id;
  const chainUses = computed(() =>
    chain.value.flatMap((item, index) => {
      if (!isInChain(item)) return [];
      if (index) return [t('CRM_AI.KEYS.RESERVE', { position: index })];
      const users = (props.accountAi.usedBy || []).map(user => user.name);
      // The Equipe de IA and the features without an agent always follow it.
      users.push(t('CRM_AI.AGENTLESS.NAME'));
      return [t('CRM_AI.KEYS.MAIN_OF', { names: users.join(', ') })];
    })
  );
  // Whoever chose the provider uses one of its keys, not all.
  const ownUses = computed(() => {
    if (props.isNew) return [];
    const isOwn =
      !props.savedKey ||
      ownKeyId(props.provider, chain.value) === props.savedKey.id;
    return isOwn ? names.value : [];
  });
  const usedBy = computed(() =>
    [...ownUses.value, ...chainUses.value].join(', ')
  );

  // Without this key, who uses it goes on with another one.
  const isCovered = computed(() => {
    const othersInList = chain.value.some(item => !isInChain(item));
    const otherKeys = (props.provider.keys || []).some(
      key =>
        key.id !== props.savedKey?.id &&
        providerReady({ key_present: true, ...key })
    );
    return othersInList || (otherKeys && !chainUses.value.length);
  });

  const keyDate = computed(() =>
    formatKeyDate(shown.value.key_updated_at, locale.value)
  );
  const refusedText = computed(() =>
    shown.value.last_error_code
      ? t('CRM_AI.KEYS.REFUSED', {
          date: formatKeyDate(shown.value.last_error_at, locale.value, true),
          reason: aiErrorLabel(t, shown.value.last_error_code),
        })
      : ''
  );

  return {
    chainUses,
    hasKey,
    isCovered,
    keyDate,
    keyId,
    name,
    refusedText,
    shown,
    title,
    usedBy,
  };
};
