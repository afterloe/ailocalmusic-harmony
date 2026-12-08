import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MusicExtensionContextHolder } from '../common/MusicExtensionContextHolder';
import { MusicLogger } from '../common/MusicLogger';
import { MusicCardData, MusicCardService } from '../service/MusicCardService';

const FORM_TAG: string = 'MusicFormAbility';

export default class MusicFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    this.ensureContext();
    const formId = this.readFormId(want);
    MusicLogger.info(FORM_TAG, 'onAddForm id=' + formId);
    if (formId.length > 0) {
      MusicCardService.addFormId(formId);
    }
    MusicCardService.buildBindingData().then((binding) => {
      if (formId.length > 0) {
        formProvider.updateForm(formId, binding).catch((error: BusinessError) => {
          MusicLogger.warn(FORM_TAG, 'initial form update failed');
        });
      }
    }).catch((error: Error) => {
      MusicLogger.warn(FORM_TAG, 'build form data failed: ' + error.message);
    });
    return formBindingData.createFormBindingData(new MusicCardData());
  }

  onUpdateForm(formId: string): void {
    this.ensureContext();
    MusicCardService.buildBindingData().then((binding) => {
      formProvider.updateForm(formId, binding).catch((error: BusinessError) => {
        MusicLogger.warn(FORM_TAG, 'form update failed');
      });
    }).catch((error: Error) => {
      MusicLogger.warn(FORM_TAG, 'build form data failed: ' + error.message);
    });
  }

  onRemoveForm(formId: string): void {
    MusicCardService.removeFormId(formId);
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  private ensureContext(): void {
    if (this.context !== undefined) {
      MusicExtensionContextHolder.setContext(this.context);
    }
  }

  private readFormId(want: Want): string {
    const parameters = want.parameters;
    if (parameters === undefined) {
      return '';
    }
    const value = parameters[formInfo.FormParam.IDENTITY_KEY];
    if (typeof value === 'string' && value.length > 0) {
      return value;
    }
    if (typeof value === 'number') {
      return value.toString();
    }
    return '';
  }
}
