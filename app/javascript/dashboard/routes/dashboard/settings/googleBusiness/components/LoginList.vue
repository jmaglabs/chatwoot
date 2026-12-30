<script setup>
// The Google logins of the account, to choose more profiles of one of them, and
// the way to enter with one more.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { enterWithGoogle, isRefused, loginText } from '../helpers';
import { useRequest } from '../useRequest';
import Notice from './Notice.vue';
import RemoveDialog from './RemoveDialog.vue';
import Section from './Section.vue';

defineProps({
  settings: { type: Object, required: true },
});
const emit = defineEmits(['choose', 'removed']);

const { t, locale } = useI18n();
const { busy, error, request } = useRequest(() =>
  t('GOOGLE_BUSINESS.REQUEST_ERROR')
);
const removeDialog = ref(null);

// One more login, or one of the list again.
const connect = connectionId =>
  request(`connect-${connectionId || 'new'}`, () =>
    enterWithGoogle({ connectionId })
  );

const statusOf = connection => {
  if (isRefused(connection))
    return connection.token_error || t('GOOGLE_BUSINESS.PROBLEMS.REFUSED');
  const names = connection.profiles.map(({ title }) => title).join(', ');
  return names
    ? t('GOOGLE_BUSINESS.LOGIN.PROFILES', { names })
    : t('GOOGLE_BUSINESS.ROW.NO_PROFILES');
};
</script>

<template>
  <Section
    :title="t('GOOGLE_BUSINESS.LOGIN.TITLE')"
    :description="t('GOOGLE_BUSINESS.LOGIN.DESCRIPTION')"
    data-testid="google-business-logins"
  >
    <Notice
      v-if="!settings.configured"
      data-testid="google-business-not-configured"
    >
      {{ t('GOOGLE_BUSINESS.LOGIN.NOT_CONFIGURED') }}
    </Notice>

    <ul
      v-if="settings.connections.length"
      class="flex flex-col gap-3 mb-0 list-none"
    >
      <li
        v-for="connection in settings.connections"
        :key="connection.id"
        class="flex flex-col min-w-0 gap-3 p-3 rounded-lg bg-n-alpha-1"
        data-testid="google-business-login"
      >
        <div class="flex flex-col min-w-0 gap-1">
          <span
            v-if="connection.google_account"
            class="break-words text-heading-3 text-n-slate-12"
          >
            {{ connection.google_account }}
          </span>
          <span class="break-words text-label-small text-n-slate-11">
            {{ loginText(t, locale, connection) }}
          </span>
          <span
            class="break-words text-label-small"
            :class="
              isRefused(connection) ? 'text-n-ruby-11' : 'text-n-slate-11'
            "
            data-testid="google-business-status"
          >
            {{ statusOf(connection) }}
          </span>
        </div>
        <div class="flex flex-wrap gap-2">
          <NextButton
            v-if="isRefused(connection)"
            :label="t('GOOGLE_BUSINESS.LOGIN.RECONNECT')"
            sm
            :is-loading="busy === `connect-${connection.id}`"
            :disabled="!!busy || !settings.configured"
            data-testid="google-business-reconnect"
            @click="connect(connection.id)"
          />
          <NextButton
            v-else
            :label="t('GOOGLE_BUSINESS.PROFILES.CHOOSE')"
            sm
            :disabled="!!busy"
            data-testid="google-business-choose"
            @click="emit('choose', connection.id)"
          />
          <NextButton
            v-if="!connection.profiles.length"
            :label="t('GOOGLE_BUSINESS.REMOVE.ACTION')"
            sm
            ruby
            ghost
            :disabled="!!busy"
            data-testid="google-business-remove"
            @click="removeDialog?.open({ connection })"
          />
        </div>
      </li>
    </ul>

    <p class="mb-0 break-words text-label-small text-n-slate-11">
      {{ t('GOOGLE_BUSINESS.LOGIN.PERMISSION_NOTE') }}
    </p>
    <div>
      <NextButton
        data-testid="google-business-connect"
        :label="
          settings.connections.length
            ? t('GOOGLE_BUSINESS.LOGIN.CONNECT_ANOTHER')
            : t('GOOGLE_BUSINESS.LOGIN.CONNECT')
        "
        :slate="!!settings.connections.length"
        :faded="!!settings.connections.length"
        :is-loading="busy === 'connect-new'"
        :disabled="!!busy || !settings.configured"
        @click="connect()"
      />
    </div>
    <Notice v-if="error" tone="ruby" data-testid="google-business-error">
      {{ error }}
    </Notice>
    <RemoveDialog ref="removeDialog" @removed="emit('removed', $event)" />
  </Section>
</template>
