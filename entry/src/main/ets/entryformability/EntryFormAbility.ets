import { Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { AuthAndShareService, FormCardPayload } from '../services/AuthAndShareService';

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const rawId: Object | undefined = want.parameters
      ? want.parameters[formInfo.FormParam.IDENTITY_KEY]
      : undefined;
    const formId: string = typeof rawId === 'string' ? rawId : '';
    AuthAndShareService.trackFormId(this.context, formId);
    const payload: FormCardPayload = AuthAndShareService.readFormPayload(this.context);
    return formBindingData.createFormBindingData(payload);
  }

  onCastToNormalForm(_formId: string): void {}

  onUpdateForm(formId: string): void {
    AuthAndShareService.updateSingleForm(this.context, formId);
  }

  onRemoveForm(formId: string): void {
    AuthAndShareService.forgetFormId(this.context, formId);
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}
