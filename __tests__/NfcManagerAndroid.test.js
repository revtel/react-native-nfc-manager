jest.mock('../src/NativeNfcManager');

import {Platform} from 'react-native';
import {
  NativeNfcManager,
  NfcManagerEmitter,
  callNative,
} from '../src/NativeNfcManager';
import * as NfcError from '../src/NfcError';

describe('NfcManager (android)', () => {
  Platform.setOS('android');
  const NfcManagerModule = require('../src/index');
  const NfcManager = NfcManagerModule.default;
  const {NfcEvents, NfcTech} = NfcManagerModule;
  const lastNativeCall = () =>
    callNative.mock.calls[callNative.mock.calls.length - 1];

  test('constructor', () => {
    expect(Platform.OS).toBe('android');
    // the NfcManager instance doest exist
    expect(!!NfcManager).toEqual(true);
  });

  test('mifareClassicHandler', async () => {
    expect(!!NfcManager.mifareClassicHandlerAndroid).toBe(true);

    try {
      // should throw exception if the data is not an array of length 16
      await NfcManager.mifareClassicHandlerAndroid.mifareClassicWriteBlock(1, [
        1,
      ]);
      expect(true).toBe(false);
    } catch (ex) {}

    // https://github.com/whitedogg13/react-native-nfc-manager/issues/371
    await NfcManager.mifareClassicHandlerAndroid.mifareClassicWriteBlock(
      5,
      Array.from({length: 16}).map((_, i) => i),
    );
  });

  test('mifareUltralightHandler', async () => {
    expect(!!NfcManager.mifareUltralightHandlerAndroid).toBe(true);

    try {
      // should throw exception if the data is not an array of length 4
      await NfcManager.mifareUltralightHandlerAndroid.mifareUltralightWritePage(
        1,
        [1],
      );
      expect(true).toBe(false);
    } catch (ex) {}

    // https://github.com/whitedogg13/react-native-nfc-manager/issues/386
    // https://github.com/whitedogg13/react-native-nfc-manager/issues/387
    await NfcManager.mifareUltralightHandlerAndroid.mifareUltralightWritePage(
      5,
      Array.from({length: 4}).map((_, i) => i),
    );
  });

  test('API: setAlertMessage', async () => {
    // test if the method stub exists and can be called without exception
    await NfcManager.setAlertMessage();
    expect(true).toBe(true);
  });

  test('API: deprecated NDEF push rejects explicitly', async () => {
    await expect(NfcManager.setNdefPushMessage([0xd1])).rejects.toBe(
      'this api is deprecated',
    );
  });

  test('API: cached NDEF remains Android-only handler behavior', async () => {
    await NfcManager.ndefHandler.getCachedNdefMessageAndroid();
    expect(lastNativeCall()[0]).toEqual('getCachedNdefMessage');
  });

  test('API: getTag opt-out retains native discovery-cache data', async () => {
    const tag = {
      id: 'cached-tag',
      techTypes: ['android.nfc.tech.Ndef'],
      ndefMessage: [{tnf: 1, payload: [1]}],
      maxSize: 504,
    };
    callNative.mockResolvedValueOnce(tag);

    await expect(NfcManager.getTag({readNdef: false})).resolves.toEqual(tag);
    expect(lastNativeCall()).toEqual(['getTag', [false]]);

    await NfcManager.getTag();
    expect(lastNativeCall()).toEqual(['getTag', [true]]);

    NativeNfcManager.setNextError('no tech request available', 'getTag');
    await expect(NfcManager.getTag({readNdef: false})).rejects.toMatchObject({
      message: 'no tech request available',
    });
  });

  test('API: timeout forwards success and native errors', async () => {
    await NfcManager.setTimeout(500);
    expect(lastNativeCall()).toEqual(['setTimeout', [500]]);

    callNative.mockResolvedValueOnce(500);
    await expect(NfcManager.getTimeout()).resolves.toBe(500);

    NativeNfcManager.setNextError('timeout unavailable', 'getTimeout');
    await expect(NfcManager.getTimeout()).rejects.toMatchObject({
      message: 'timeout unavailable',
    });
  });

  test.each([
    ['transceive', (bytes) => NfcManager.transceive(bytes)],
    [
      'isoDepHandler.transceive',
      (bytes) => NfcManager.isoDepHandler.transceive(bytes),
    ],
  ])(
    '%s distinguishes a native security violation from other failures',
    async (_, transceive) => {
      const bytes = [0x01];

      NativeNfcManager.setNextError('security violation', 'transceive');
      const failure = transceive(bytes);
      await expect(failure).rejects.toBeInstanceOf(
        NfcManagerModule.NfcError.SecurityViolation,
      );
      await expect(failure).rejects.toHaveProperty(
        'message',
        'security violation',
      );
      await expect(failure).rejects.not.toHaveProperty('nativeDetail');
      expect(lastNativeCall()).toEqual(['transceive', [bytes]]);

      for (const [code, nativeDetail] of [
        [
          'stale-tag',
          'Android reported that the NFC tag handle is no longer valid.',
        ],
        [
          'payment-reader-permission',
          'Android referenced android.permission.NFC_PAYMENT_AID_READER.',
        ],
      ]) {
        NativeNfcManager.setNextError(
          `security violation:${code}`,
          'transceive',
        );
        const knownFailure = transceive(bytes);
        await expect(knownFailure).rejects.toBeInstanceOf(
          NfcManagerModule.NfcError.SecurityViolation,
        );
        await expect(knownFailure).rejects.toMatchObject({
          message: 'security violation',
          nativeDetail,
        });
      }

      NativeNfcManager.setNextError('transceive fail', 'transceive');
      const genericFailure = transceive(bytes);
      await expect(genericFailure).rejects.toBeInstanceOf(
        NfcError.NfcErrorBase,
      );
      await expect(genericFailure).rejects.not.toBeInstanceOf(
        NfcError.SecurityViolation,
      );
      await expect(genericFailure).rejects.toHaveProperty(
        'message',
        'transceive fail',
      );

      await expect(genericFailure).rejects.not.toHaveProperty('nativeDetail');

      callNative.mockResolvedValueOnce([0x90, 0x00]);
      await expect(transceive(bytes)).resolves.toEqual([0x90, 0x00]);
    },
  );

  test('API: getNfcAntennaInfo forwards the native result', async () => {
    const antennaInfo = {
      deviceWidth: 77,
      deviceHeight: 161,
      deviceFoldable: false,
      availableNfcAntennas: [{locationX: 23, locationY: 45}],
    };
    callNative.mockResolvedValueOnce(antennaInfo);
    await expect(NfcManager.getNfcAntennaInfo()).resolves.toEqual(antennaInfo);
    expect(lastNativeCall()).toEqual(['getNfcAntennaInfo']);

    callNative.mockResolvedValueOnce(null);
    await expect(NfcManager.getNfcAntennaInfo()).resolves.toBeNull();

    NativeNfcManager.setNextError(
      'antenna info unavailable',
      'getNfcAntennaInfo',
    );
    await expect(NfcManager.getNfcAntennaInfo()).rejects.toMatchObject({
      message: 'antenna info unavailable',
    });
  });

  test('API: state-change events deliver their native payload', () => {
    const onStateChanged = jest.fn();
    const state = {state: 'on'};
    NfcManager.setEventListener(NfcEvents.StateChanged, onStateChanged);
    NfcManagerEmitter._testTriggerCallback(NfcEvents.StateChanged, state);
    expect(onStateChanged).toHaveBeenCalledWith(state);
  });

  test('API: temporary tag registration is cleaned up on cancellation', async () => {
    callNative.mockClear();
    callNative.mockResolvedValueOnce(false);

    await NfcManager.requestTechnology(NfcTech.NfcA, {alertMessage: 'Tap'});
    await NfcManager.cancelTechnologyRequest({delayMsAndroid: 0});

    expect(callNative.mock.calls.map(([method]) => method)).toEqual([
      'hasTagEventRegistration',
      'registerTagEvent',
      'requestTechnology',
      'cancelTechnologyRequest',
      'unregisterTagEvent',
    ]);
    expect(NfcManager.cleanUpTagRegistration).toBe(false);
  });

  test('API: repeated request error reaches a terminal rejection', async () => {
    callNative.mockResolvedValueOnce(true);
    NativeNfcManager.setNextError(
      'Duplicated registration',
      'requestTechnology',
    );
    await expect(
      NfcManager.requestTechnology(NfcTech.Ndef),
    ).rejects.toMatchObject({message: 'Duplicated registration'});
  });

  test('API: MIFARE constants remain available', () => {
    expect(NfcManager.MIFARE_BLOCK_SIZE).toBe(16);
    expect(NfcManager.MIFARE_ULTRALIGHT_PAGE_SIZE).toBe(4);
    expect(NfcManager.MIFARE_ULTRALIGHT_TYPE).toBe(1);
    expect(NfcManager.MIFARE_ULTRALIGHT_TYPE_C).toBe(2);
    expect(NfcManager.MIFARE_ULTRALIGHT_TYPE_UNKNOWN).toBe(-1);
  });

  test('NfcError', async () => {
    try {
      NativeNfcManager.setNextError('cancelled');
      await NfcManager.requestTechnology(NfcTech.Ndef);
    } catch (ex) {
      if (!(ex instanceof NfcError.UserCancel)) {
        expect(true).toBe(false);
      }
    }
  });
});
