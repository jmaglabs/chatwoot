<script setup>
// The Google login this profile uses, and the way out.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { enterWithGoogle, isRefused, loginText } from '../helpers';
import { useRequest } from '../useRequest';
import Notice from './Notice.vue';
import RemoveDialog from './RemoveDialog.vue';
import Section from './Section.vue';

const props = defineProps({
  connection: { type: Object, required: true },
  profile: { type: Object, required: true },
  configured: { type: Boolean, default: false },
});
const emit = defineEmits(['removed']);

const { t, locale } = useI18n();
const { busy, error, request } = useRequest(() =>
  t('GOOGLE_BUSINESS.REQUEST_ERROR')
);
const removeDialog = ref(null);

const refused = computed(() => isRefused(props.connection));
const others = computed(() =>
  props.connection.profiles
    .filter(({ id }) => id !== props.profile.id)
    .map(({ title }) => title)
    .join(', ')
);

const connect = () =>
  request('connect', () =>
    enterWithGoogle({
      connectionId: props.connection.id,
      profileId: props.profile.id,
    })
  );
</script>

<template>
  <div class="flex flex-col min-w-0 gap-6">
    <Section
      :title="t('GOOGLE_BUSINESS.LOGIN.TITLE')"
      data-testid="google-business-login"
    >
      <div class="flex flex-col min-w-0 gap-1">
        <span
          v-if="connection.google_account"
          class="break-words text-heading-3 text-n-slate-12"
          data-testid="google-business-account"
        >
          {{ connection.google_account }}
        </span>
        <span class="break-words text-body-main text-n-slate-11">
          {{ loginText(t, locale, connection) }}
        </span>
        <span
          class="break-words text-body-main"
          :class="refused ? 'text-n-ruby-11' : 'text-n-teal-11'"
          data-testid="google-business-status"
        >
          {{
            refused
              ? connection.token_error || t('GOOGLE_BUSINESS.PROBLEMS.REFUSED')
              : t('GOOGLE_BUSINESS.LOGIN.WORKING')
          }}
        </span>
        <span
          v-if="others"
          class="break-words text-body-main text-n-slate-11"
          data-testid="google-business-shared"
        >
          {{ t('GOOGLE_BUSINESS.LOGIN.SHARED', { names: others }) }}
        </span>
      </div>
      <Notice v-if="!configured" data-testid="google-business-not-configured">
        {{ t('GOOGLE_BUSINESS.LOGIN.NOT_CONFIGURED') }}
      </Notice>
      <div>
        <NextButton
          data-testid="google-business-connect"
          :label="t('GOOGLE_BUSINESS.LOGIN.RECONNECT')"
          :slate="!refused"
          :faded="!refused"
          :is-loading="busy === 'connect'"
          :disabled="!!busy || !configured"
          @click="connect"
        />
      </div>
      <Notice v-if="error" tone="ruby" data-testid="google-business-error">
        {{ error }}
      </Notice>
    </Section>

    <Section
      :title="t('GOOGLE_BUSINESS.REMOVE.SECTION')"
      :description="t('GOOGLE_BUSINESS.REMOVE.DESCRIPTION')"
    >
      <div>
        <NextButton
          data-testid="google-business-remove"
          :label="t('GOOGLE_BUSINESS.REMOVE.ACTION')"
          ruby
          faded
          @click="removeDialog?.open({ connection, profile })"
        />
      </div>
    </Section>
    <RemoveDialog ref="removeDialog" @removed="emit('removed')" />
  </div>
</template>
