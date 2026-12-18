import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { preferences, uniformTypeDescriptor } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { systemShare } from '@kit.ShareKit';
import { userAuth } from '@kit.UserAuthenticationKit';
import { AppConstants } from '../common/Constants';
import { IAuthBackend } from '../core/VaultOrchestrator';

export interface FormCardPayload {
  recentCount: number;
  invoiceCount: number;
  tierBadge: string;
  statusHint: string;
}

const TAG: string = 'AuthAndShareService';
const KEY_FORM_IDS: string = 'prism_form_ids';
const KEY_CARD_RECENT: string = 'card_recent_count';
const KEY_CARD_INVOICE: string = 'card_invoice_count';
const KEY_CARD_TIER: string = 'card_tier_badge';

export class AuthAndShareService {
  private static isBiometricTypeAvailable(authType: userAuth.UserAuthType): boolean {
    try {
      userAuth.getAvailableStatus(authType, userAuth.AuthTrustLevel.ATL2);
      return true;
    } catch (_e) {
      try {
        userAuth.getAvailableStatus(authType, userAuth.AuthTrustLevel.ATL1);
        return true;
      } catch (_e2) {
        return false;
      }
    }
  }

  static isUserAuthSupported(): boolean {
    return (
      AuthAndShareService.isBiometricTypeAvailable(userAuth.UserAuthType.FACE) ||
      AuthAndShareService.isBiometricTypeAvailable(userAuth.UserAuthType.FINGERPRINT) ||
      AuthAndShareService.isBiometricTypeAvailable(userAuth.UserAuthType.PIN)
    );
  }

  static async authenticateUser(
    context: common.UIAbilityContext | null,
    promptTitle: string = '验证身份以解锁棱镜密扫隐私保险箱'
  ): Promise<boolean> {
    const candidates: userAuth.UserAuthType[] = [];
    if (AuthAndShareService.isBiometricTypeAvailable(userAuth.UserAuthType.FACE)) {
      candidates.push(userAuth.UserAuthType.FACE);
    }
    if (AuthAndShareService.isBiometricTypeAvailable(userAuth.UserAuthType.FINGERPRINT)) {
      candidates.push(userAuth.UserAuthType.FINGERPRINT);
    }
    if (AuthAndShareService.isBiometricTypeAvailable(userAuth.UserAuthType.PIN)) {
      candidates.push(userAuth.UserAuthType.PIN);
    }
    if (candidates.length === 0) {
      // Simulator or device without enrolled screen lock/biometrics
      return false;
    }

    const challenge: Uint8Array = new Uint8Array(16);
    const now: number = Date.now();
    for (let i = 0; i < challenge.length; i++) {
      challenge[i] = ((now >> (i % 8)) + i * 17) & 0xff;
    }

    return await new Promise<boolean>((resolve: (value: boolean) => void): void => {
      try {
        const authParam: userAuth.AuthParam = {
          challenge: challenge,
          authType: candidates,
          authTrustLevel: userAuth.AuthTrustLevel.ATL1
        };
        const widgetParam: userAuth.WidgetParam = {
          title: promptTitle,
          uiContext: context || undefined
        };
        const instance: userAuth.UserAuthInstance = userAuth.getUserAuthInstance(authParam, widgetParam);
        const callback: userAuth.IAuthCallback = {
          onResult: (result: userAuth.UserAuthResult): void => {
            try {
              instance.off('result', callback);
            } catch (_e) {}
            resolve(result.result === userAuth.UserAuthResultCode.SUCCESS);
          }
        };
        instance.on('result', callback);
        instance.start();
      } catch (e) {
        hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'userAuth failed: %{public}s',
          e instanceof Error ? e.message : 'unknown');
        resolve(false);
      }
    });
  }

  static async requestCameraPermission(context: common.UIAbilityContext): Promise<boolean> {
    const permission: Permissions = 'ohos.permission.CAMERA';
    try {
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const bundleInfo: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
      );
      const tokenId: number = bundleInfo.appInfo.accessTokenId;
      const status: abilityAccessCtrl.GrantStatus = atManager.checkAccessTokenSync(tokenId, permission);
      if (status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        return true;
      }
      const reqRes = await atManager.requestPermissionsFromUser(context, [permission]);
      if (reqRes.authResults && reqRes.authResults.length > 0 && reqRes.authResults[0] === 0) {
        return true;
      }
      return false;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'requestCameraPermission error: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return false;
    }
  }

  static async capturePhoto(context: common.UIAbilityContext): Promise<string> {
    const granted: boolean = await AuthAndShareService.requestCameraPermission(context);
    if (!granted) {
      return '';
    }
    let targetPath: string = '';
    try {
      const vaultDir: string = `${context.cacheDir}/cam_capture`;
      try {
        if (!fs.accessSync(vaultDir)) {
          fs.mkdirSync(vaultDir, true);
        }
      } catch (_e) {}
      targetPath = `${vaultDir}/scan_${Date.now()}.jpg`;
      const f: fs.File = fs.openSync(targetPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE);
      fs.closeSync(f.fd);
      const saveUri: string = fileUri.getUriFromPath(targetPath);

      const profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK,
        saveUri: saveUri
      };
      const result: cameraPicker.PickerResult = await cameraPicker.pick(
        context,
        [cameraPicker.PickerMediaType.PHOTO],
        profile
      );
      if (result && result.resultCode === 0 && result.resultUri && result.resultUri.length > 0) {
        return result.resultUri;
      }
      try {
        if (targetPath.length > 0 && fs.accessSync(targetPath)) {
          fs.unlinkSync(targetPath);
        }
      } catch (_e) {}
      return '';
    } catch (e) {
      try {
        if (targetPath.length > 0 && fs.accessSync(targetPath)) {
          fs.unlinkSync(targetPath);
        }
      } catch (_e2) {}
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'cameraPicker failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return '';
    }
  }

  static async pickImages(maxSelect: number = 1): Promise<string[]> {
    try {
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const options: photoAccessHelper.PhotoSelectOptions = {
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: Math.max(1, maxSelect)
      };
      const res: photoAccessHelper.PhotoSelectResult = await photoPicker.select(options);
      return res && res.photoUris ? res.photoUris : [];
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'PhotoViewPicker closed/failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return [];
    }
  }

  static async pickPdfDocuments(
    context: common.UIAbilityContext,
    maxSelect: number = 9
  ): Promise<string[]> {
    try {
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = Math.max(1, maxSelect);
      options.fileSuffixFilters = ['.pdf'];
      const uris: Array<string> = await docPicker.select(options);
      return uris || [];
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'DocumentViewPicker(pdf) closed/failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return [];
    }
  }

  static async pickJsonFileText(context: common.UIAbilityContext): Promise<string> {
    try {
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['.json'];
      const uris: Array<string> = await docPicker.select(options);
      if (!uris || uris.length === 0) {
        return '';
      }
      const bytes: Uint8Array = AuthAndShareService.readFileBytesSync(uris[0]);
      return util.TextDecoder.create('utf-8').decodeToString(bytes);
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'pickJsonFileText failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return '';
    }
  }

  static async saveBytesToPickedDocument(
    context: common.UIAbilityContext,
    suggestedName: string,
    bytes: Uint8Array
  ): Promise<string> {
    try {
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [suggestedName];
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (!uris || uris.length === 0) {
        return '';
      }
      const targetUri: string = uris[0];
      const file: fs.File = fs.openSync(
        targetUri,
        fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC
      );
      try {
        const writeBuf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
        fs.writeSync(file.fd, writeBuf);
      } finally {
        fs.closeSync(file.fd);
      }
      return targetUri;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'saveBytesToPickedDocument failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return '';
    }
  }

  static async saveTextToPickedDocument(
    context: common.UIAbilityContext,
    suggestedName: string,
    content: string
  ): Promise<string> {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const encoded: Uint8Array = encoder.encodeInto(content);
    return await AuthAndShareService.saveBytesToPickedDocument(context, suggestedName, encoded);
  }

  static readFileBytesSync(uriOrPath: string): Uint8Array {
    const file: fs.File = fs.openSync(uriOrPath, fs.OpenMode.READ_ONLY);
    try {
      const stat: fs.Stat = fs.statSync(file.fd);
      const size: number = Math.max(0, stat.size);
      const buf: ArrayBuffer = new ArrayBuffer(size);
      let offset: number = 0;
      while (offset < size) {
        const n: number = fs.readSync(file.fd, buf, { offset: offset, length: size - offset });
        if (n <= 0) {
          break;
        }
        offset += n;
      }
      return new Uint8Array(buf, 0, offset);
    } finally {
      try {
        fs.closeSync(file.fd);
      } catch (_e) {}
    }
  }

  static writeSandboxBytesSync(
    context: common.Context,
    subDir: string,
    fileName: string,
    bytes: Uint8Array
  ): string {
    const dir: string = `${context.filesDir}/${subDir}`;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (_e) {}
    const fullPath: string = `${dir}/${fileName}`;
    const file: fs.File = fs.openSync(
      fullPath,
      fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC
    );
    try {
      const buf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      fs.writeSync(file.fd, buf);
    } finally {
      fs.closeSync(file.fd);
    }
    return fileUri.getUriFromPath(fullPath);
  }

  static async shareFile(
    context: common.UIAbilityContext,
    fileUriStr: string,
    title: string,
    kind: 'image' | 'pdf' | 'csv' | 'json'
  ): Promise<boolean> {
    if (!fileUriStr) {
      return false;
    }
    try {
      let utd: string = uniformTypeDescriptor.UniformDataType.FILE;
      let label: string = 'FILE';
      let previewMode: systemShare.SharePreviewMode = systemShare.SharePreviewMode.DEFAULT;
      if (kind === 'image') {
        utd = uniformTypeDescriptor.UniformDataType.IMAGE;
        label = 'IMAGE';
        previewMode = systemShare.SharePreviewMode.DETAIL;
      } else if (kind === 'pdf') {
        utd = uniformTypeDescriptor.UniformDataType.PDF;
        label = 'FILE';
      } else if (kind === 'csv' || kind === 'json') {
        utd = uniformTypeDescriptor.UniformDataType.PLAIN_TEXT;
        label = 'FILE';
      }

      const record: systemShare.SharedRecord = {
        utd: utd,
        uri: fileUriStr,
        title: title,
        label: label
      };
      const shareData: systemShare.SharedData = new systemShare.SharedData(record);
      const controller: systemShare.ShareController = new systemShare.ShareController(shareData);
      await controller.show(context, {
        previewMode: previewMode,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
      return true;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'ShareKit show failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return false;
    }
  }

  static async copyPlainText(text: string): Promise<boolean> {
    try {
      const sysPb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await sysPb.setData(data);
      return true;
    } catch (e) {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'copyPlainText failed: %{public}s',
        e instanceof Error ? e.message : 'unknown');
      return false;
    }
  }

  static async readPasteboardPlainText(): Promise<string> {
    try {
      const sysPb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const data: pasteboard.PasteData = await sysPb.getData();
      return data ? (data.getPrimaryText() || '') : '';
    } catch (_e) {
      return '';
    }
  }

  static getAppVersionName(): string {
    try {
      const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT
      );
      return info && info.versionName ? info.versionName : AppConstants.APP_VERSION;
    } catch (_e) {
      return AppConstants.APP_VERSION;
    }
  }

  static computeSandboxVaultBytes(context: common.Context): number {
    const dirs: string[] = [
      `${context.filesDir}/vault`,
      `${context.cacheDir}/cam_capture`
    ];
    let total: number = 0;
    for (let d = 0; d < dirs.length; d++) {
      const dir: string = dirs[d];
      try {
        if (!fs.accessSync(dir)) {
          continue;
        }
        const names: string[] = fs.listFileSync(dir);
        for (let i = 0; i < names.length; i++) {
          const full: string = `${dir}/${names[i]}`;
          try {
            const st: fs.Stat = fs.statSync(full);
            if (!st.isDirectory()) {
              total += st.size;
            }
          } catch (_e) {}
        }
      } catch (_e) {}
    }
    return total;
  }

  static clearSandboxVaultFiles(context: common.Context): number {
    const dirs: string[] = [
      `${context.filesDir}/vault`,
      `${context.cacheDir}/cam_capture`
    ];
    let deletedCount: number = 0;
    for (let d = 0; d < dirs.length; d++) {
      const dir: string = dirs[d];
      try {
        if (!fs.accessSync(dir)) {
          continue;
        }
        const names: string[] = fs.listFileSync(dir);
        for (let i = 0; i < names.length; i++) {
          const full: string = `${dir}/${names[i]}`;
          try {
            if (!fs.statSync(full).isDirectory()) {
              fs.unlinkSync(full);
              deletedCount++;
            }
          } catch (_e) {}
        }
      } catch (_e) {}
    }
    return deletedCount;
  }

  static purgeExpiredVaultFiles(context: common.Context, maxAgeHours: number): number {
    if (maxAgeHours <= 0) {
      return 0;
    }
    const maxAgeMs: number = maxAgeHours * 3600 * 1000;
    const nowSec: number = Math.floor(Date.now() / 1000);
    const maxAgeSec: number = Math.floor(maxAgeMs / 1000);
    const dir: string = `${context.filesDir}/vault`;
    let purged: number = 0;
    try {
      if (!fs.accessSync(dir)) {
        return 0;
      }
      const names: string[] = fs.listFileSync(dir);
      for (let i = 0; i < names.length; i++) {
        const full: string = `${dir}/${names[i]}`;
        try {
          const st: fs.Stat = fs.statSync(full);
          if (!st.isDirectory() && nowSec - st.mtime > maxAgeSec) {
            fs.unlinkSync(full);
            purged++;
          }
        } catch (_e) {}
      }
    } catch (_e) {}
    return purged;
  }

  // ---- FormKit 2x2 Widget Helpers ----
  private static getCardPrefs(context: common.Context): preferences.Preferences | null {
    try {
      return preferences.getPreferencesSync(context, { name: AppConstants.PREFS_NAME });
    } catch (_e) {
      return null;
    }
  }

  static readFormPayload(context: common.Context): FormCardPayload {
    const prefs: preferences.Preferences | null = AuthAndShareService.getCardPrefs(context);
    if (!prefs) {
      return {
        recentCount: 0,
        invoiceCount: 0,
        tierBadge: '纯离线',
        statusHint: '本机零上传 · 随时脱敏'
      };
    }
    try {
      const recentCount: number = prefs.getSync(KEY_CARD_RECENT, 0) as number;
      const invoiceCount: number = prefs.getSync(KEY_CARD_INVOICE, 0) as number;
      const tierBadge: string = prefs.getSync(KEY_CARD_TIER, '纯离线') as string;
      const hint: string = recentCount > 0 || invoiceCount > 0
        ? `已暂存 ${recentCount} 份 · 发票 ${invoiceCount} 张`
        : '本机零上传 · 一键脱敏';
      return {
        recentCount: recentCount,
        invoiceCount: invoiceCount,
        tierBadge: tierBadge || '纯离线',
        statusHint: hint
      };
    } catch (_e) {
      return {
        recentCount: 0,
        invoiceCount: 0,
        tierBadge: '纯离线',
        statusHint: '本机零上传 · 随时脱敏'
      };
    }
  }

  static trackFormId(context: common.Context, formId: string): void {
    if (!formId) return;
    const prefs: preferences.Preferences | null = AuthAndShareService.getCardPrefs(context);
    if (!prefs) return;
    try {
      const ids: string[] = AuthAndShareService.readFormIds(prefs);
      if (!ids.includes(formId)) {
        ids.push(formId);
        prefs.putSync(KEY_FORM_IDS, JSON.stringify(ids));
        prefs.flush().catch((): void => {});
      }
    } catch (_e) {}
  }

  static forgetFormId(context: common.Context, formId: string): void {
    if (!formId) return;
    const prefs: preferences.Preferences | null = AuthAndShareService.getCardPrefs(context);
    if (!prefs) return;
    try {
      const ids: string[] = AuthAndShareService.readFormIds(prefs).filter((id: string): boolean => id !== formId);
      prefs.putSync(KEY_FORM_IDS, JSON.stringify(ids));
      prefs.flush().catch((): void => {});
    } catch (_e) {}
  }

  static updateSingleForm(context: common.Context, formId: string): void {
    const payload: FormCardPayload = AuthAndShareService.readFormPayload(context);
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(payload);
    formProvider.updateForm(formId, binding).catch((e: BusinessError): void => {
      hilog.warn(AppConstants.HILOG_DOMAIN, TAG, 'updateForm skipped: code=%{public}s',
        e && e.code !== undefined ? e.code.toString() : 'unknown');
    });
  }

  static publishFormSummary(
    context: common.Context,
    recentCount: number,
    invoiceCount: number,
    tierBadge: string
  ): void {
    const prefs: preferences.Preferences | null = AuthAndShareService.getCardPrefs(context);
    if (!prefs) return;
    try {
      prefs.putSync(KEY_CARD_RECENT, recentCount);
      prefs.putSync(KEY_CARD_INVOICE, invoiceCount);
      prefs.putSync(KEY_CARD_TIER, tierBadge);
      prefs.flush().catch((): void => {});
      const ids: string[] = AuthAndShareService.readFormIds(prefs);
      if (ids.length === 0) return;
      const payload: FormCardPayload = AuthAndShareService.readFormPayload(context);
      const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(payload);
      for (let i = 0; i < ids.length; i++) {
        formProvider.updateForm(ids[i], binding).catch((): void => {});
      }
    } catch (_e) {}
  }

  private static readFormIds(prefs: preferences.Preferences): string[] {
    try {
      const raw: string = prefs.getSync(KEY_FORM_IDS, '[]') as string;
      const parsed: string[] = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }
}

export class UserAuthBackend implements IAuthBackend {
  private getContextFn: () => common.UIAbilityContext | null;

  constructor(getContextFn: () => common.UIAbilityContext | null) {
    this.getContextFn = getContextFn;
  }

  async authenticate(): Promise<boolean> {
    return await AuthAndShareService.authenticateUser(this.getContextFn());
  }
}
