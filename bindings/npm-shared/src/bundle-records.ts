// Direct DanmakuBundle construction from plain records (LiteRecord-compatible) with canonical
// Appearance/ColorStop/OriginMeta/OriginRecord/OriginLink/WeightSignal and MoonBit SHA-256 content_digest.

import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { TimestampSchema } from "@bufbuild/protobuf/wkt";
import {
  BundleHeaderSchema,
  DanmakuBundleSchema,
  type DanmakuBundle,
} from "./gen/dan_any/v3/bundle_pb.js";
import {
  AuthorSchema,
  ClassificationSchema,
  DanmakuRecordSchema,
  DanmakuSchema,
  DanmakuTimeSchema,
  Tag,
} from "./gen/dan_any/v3/danmaku_pb.js";
import {
  AppearanceSchema,
  ColorStopSchema,
  FontStyleSchema,
  Placement,
  TextGradientSchema,
} from "./gen/dan_any/v3/appearance_pb.js";
import { DanmakuContentSchema } from "./gen/dan_any/v3/content_pb.js";
import { IdentifierSchema } from "./gen/dan_any/v3/common_pb.js";
import { MediaIdentifierSchema } from "./gen/dan_any/v3/media_pb.js";
import { WeightSignalSchema } from "./gen/dan_any/v3/processing_pb.js";
import {
  Fidelity,
  FidelitySummarySchema,
  OriginAttachmentSchema,
  OriginLinkSchema,
  OriginMetaSchema,
  OriginRecordSchema,
} from "./gen/dan_any/v3/provenance_pb.js";

export interface BundleRecordInput {
  id?: string;
  positionMs: number;
  durationMs?: number;
  /** Unified Placement: 1=SCROLL_RTL, 2=SCROLL_LTR, 3=TOP, 4=BOTTOM (default 1). */
  placement?: number;
  /** 24-bit RGB color (0x000000 - 0xFFFFFF, default 0xFFFFFF). */
  colorRgb?: number;
  /** 24-bit gradient end RGB, or -1 / undefined if no gradient. */
  gradEndRgb?: number;
  /** Optional multi-stop gradient RGBs (overrides colorRgb + gradEndRgb when length >= 2). */
  gradientColors?: readonly number[];
  /** Font size in px (default 25; omitted when <= 0). */
  fontSize?: number;
  /** Opacity 0-100, or -1 / undefined when unspecified. */
  opacity?: number;
  bold?: boolean;
  /** Unix send timestamp in seconds (0 / undefined = unspecified, never fabricated). */
  sendTime?: number;
  author?: string;
  text: string;
  /** Origin platform/source tag (e.g. "bili", "tencent", "ddplay"). */
  sourceTag?: string;
  platform?: string;
  originDomain?: string;
  platformId?: string;
  /** Bitmask matching LITE_FLAG_* (2=DOWNGRADED, 4=PROTECTED, 8=FROM_LIVE). */
  flags?: number;
  /** Optional normalized weight in [0, 1] emitted as WeightSignal. */
  weight?: number;
}

export interface CreateBundleFromRecordsOptions {
  /** Default platform when record.platform / record.sourceTag is absent (default "ddplay"). */
  platform?: string;
  /** Default author/origin identifier domain (default = resolved platform). */
  originDomain?: string;
  /** Source format tag for OriginMeta (default `${platform}.json`). */
  format?: string;
  /** Media identifier for OriginMeta.sourceMedia.mediaId. */
  mediaId?: string;
  /** Adapter ID recorded in OriginMeta.adapterId (default "dan_any.records"). */
  adapterId?: string;
  /** Adapter version recorded in OriginMeta.adapterVersion (default "1"). */
  adapterVersion?: string;
  /** Optional bundle title in BundleHeader. */
  title?: string;
}

function toPlacement(value?: number): Placement {
  switch (value) {
    case 2:
      return Placement.SCROLL_LTR;
    case 3:
      return Placement.TOP;
    case 4:
      return Placement.BOTTOM;
    case 0:
      return Placement.UNSPECIFIED;
    default:
      return Placement.SCROLL_RTL;
  }
}

function toTags(flags?: number): Tag[] {
  if (!flags) return [];
  const tags: Tag[] = [];
  if ((flags & 4) !== 0) tags.push(Tag.PROTECTED);
  if ((flags & 8) !== 0) tags.push(Tag.FROM_LIVE);
  if ((flags & 2) !== 0) tags.push(Tag.DOWNGRADED);
  return tags;
}

function toColorArgb(rgb: number): number {
  return (0xff000000 | (Math.trunc(rgb) & 0xffffff)) >>> 0;
}

function buildUnsignedBundle(
  records: readonly BundleRecordInput[],
  options?: CreateBundleFromRecordsOptions,
): DanmakuBundle {
  const defaultPlatform = options?.platform?.trim() || "ddplay";
  const mediaId = options?.mediaId ?? "";
  const adapterId = options?.adapterId ?? "dan_any.records";
  const adapterVersion = options?.adapterVersion ?? "1";

  const originMetas: ReturnType<typeof create<typeof OriginMetaSchema>>[] = [];
  const metaIndexByKey = new Map<string, number>();
  const ensureMeta = (platform: string): number => {
    const format = options?.format ?? `${platform}.json`;
    const key = `${platform}\0${format}`;
    const existing = metaIndexByKey.get(key);
    if (existing !== undefined) return existing;
    const idx = originMetas.length;
    metaIndexByKey.set(key, idx);
    originMetas.push(
      create(OriginMetaSchema, {
        platform,
        format,
        sourceMedia: create(MediaIdentifierSchema, { platform, mediaId }),
        adapterId,
        adapterVersion,
        defaultFidelity: create(FidelitySummarySchema, {
          byteFidelity: Fidelity.EXACT_SEMANTIC,
          semanticFidelity: Fidelity.EXACT_SEMANTIC,
        }),
      }),
    );
    return idx;
  };

  const outRecords: ReturnType<typeof create<typeof DanmakuRecordSchema>>[] = [];
  const origins: ReturnType<typeof create<typeof OriginRecordSchema>>[] = [];
  const originLinks: ReturnType<typeof create<typeof OriginLinkSchema>>[] = [];
  const weightSignals: ReturnType<typeof create<typeof WeightSignalSchema>>[] = [];

  for (let i = 0; i < records.length; i++) {
    const r = records[i]!;
    const platform = r.platform?.trim() || r.sourceTag?.trim() || defaultPlatform;
    const domain = r.originDomain?.trim() || options?.originDomain?.trim() || platform;
    const metaIndex = ensureMeta(platform);
    const id = r.id && r.id.length > 0 ? r.id : String(i + 1);
    const posMs = Math.max(0, Math.min(0xffffffff, Math.trunc(r.positionMs ?? 0))) >>> 0;
    const rgb = (r.colorRgb ?? 0xffffff) & 0xffffff;

    let gradient: ReturnType<typeof create<typeof TextGradientSchema>> | undefined;
    if (r.gradientColors && r.gradientColors.length >= 2) {
      gradient = create(TextGradientSchema, {
        stops: r.gradientColors.map((c) => create(ColorStopSchema, { colorArgb: toColorArgb(c) })),
      });
    } else if (r.gradEndRgb != null && r.gradEndRgb >= 0) {
      gradient = create(TextGradientSchema, {
        stops: [
          create(ColorStopSchema, { colorArgb: toColorArgb(rgb) }),
          create(ColorStopSchema, { colorArgb: toColorArgb(r.gradEndRgb) }),
        ],
      });
    }

    const fontSize = r.fontSize === undefined ? 25 : Math.trunc(r.fontSize);
    const opacity =
      r.opacity != null && r.opacity >= 0
        ? Math.max(0, Math.min(100, Math.trunc(r.opacity)))
        : undefined;

    const tags = toTags(r.flags);
    const authorId = r.author?.trim() ?? "";
    const sendSec = r.sendTime != null && Number.isFinite(r.sendTime) && r.sendTime > 0
      ? BigInt(Math.trunc(r.sendTime))
      : undefined;

    const data = create(DanmakuSchema, {
      time: create(DanmakuTimeSchema, {
        positionMs: posMs,
        ...(r.durationMs != null && r.durationMs >= 0
          ? { durationMs: Math.trunc(r.durationMs) >>> 0 }
          : {}),
      }),
      ...(authorId.length > 0
        ? {
            author: create(AuthorSchema, {
              id: create(IdentifierSchema, { domain, id: authorId }),
            }),
          }
        : {}),
      ...(tags.length > 0 ? { classification: create(ClassificationSchema, { tags }) } : {}),
      appearance: create(AppearanceSchema, {
        placement: toPlacement(r.placement),
        font: create(FontStyleSchema, {
          ...(fontSize > 0 ? { sizePx: fontSize >>> 0 } : {}),
          colorArgb: toColorArgb(rgb),
          ...(opacity !== undefined ? { opacity } : {}),
          ...(gradient ? { gradient } : {}),
          ...(r.bold !== undefined ? { bold: r.bold } : {}),
        }),
      }),
      content: create(DanmakuContentSchema, {
        body: { case: "text", value: String(r.text ?? "") },
      }),
      ...(sendSec !== undefined
        ? { sendTime: create(TimestampSchema, { seconds: sendSec, nanos: 0 }) }
        : {}),
    });

    outRecords.push(create(DanmakuRecordSchema, { id, data }));

    const platformId = r.platformId ?? (r.id && r.id.length > 0 ? r.id : "");
    const originId = `${platform}:${id}:${i}`;
    origins.push(
      create(OriginRecordSchema, {
        id: originId,
        metaIndex,
        ...(platformId.length > 0
          ? { sourceDanmaku: create(IdentifierSchema, { domain, id: platformId }) }
          : {}),
        ...(authorId.length > 0
          ? { sourceAuthor: create(IdentifierSchema, { domain, id: authorId }) }
          : {}),
        platformId,
      }),
    );
    originLinks.push(
      create(OriginLinkSchema, {
        recordId: id,
        origins: [create(OriginAttachmentSchema, { originId })],
      }),
    );

    if (r.weight != null && Number.isFinite(r.weight)) {
      weightSignals.push(
        create(WeightSignalSchema, {
          targetRecordId: id,
          value: Math.max(0, Math.min(1, r.weight)),
          algorithmId: adapterId,
          algorithmVersion: adapterVersion,
        }),
      );
    }
  }

  return create(DanmakuBundleSchema, {
    records: outRecords,
    origins,
    originLinks,
    originMetas,
    weightSignals,
    header: create(BundleHeaderSchema, {
      formatVersion: 1,
      ...(options?.title !== undefined ? { title: options.title } : {}),
    }),
  });
}

/** Build a serialized DanmakuBundle with canonical SHA-256 content_digest for every record. */
export function buildBundleBytesFromRecords(
  records: readonly BundleRecordInput[],
  fillDigestsBytes: (bundleBytes: Uint8Array) => Uint8Array,
  options?: CreateBundleFromRecordsOptions,
): Uint8Array {
  const unsignedBytes = toBinary(DanmakuBundleSchema, buildUnsignedBundle(records, options));
  return fillDigestsBytes(unsignedBytes);
}

/** Build a decoded DanmakuBundle with canonical SHA-256 content_digest for every record. */
export function buildBundleFromRecords(
  records: readonly BundleRecordInput[],
  fillDigestsBytes: (bundleBytes: Uint8Array) => Uint8Array,
  options?: CreateBundleFromRecordsOptions,
): DanmakuBundle {
  return fromBinary(
    DanmakuBundleSchema,
    buildBundleBytesFromRecords(records, fillDigestsBytes, options),
  );
}
