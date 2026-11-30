// Contract C: a menu photo is sent as JPEG, long edge at most 1600 px, quality 0.9. JPEG (or PNG)
// is also what Chrome's on-device model accepts; any other type would silently go to the cloud.

/** 1600 px keeps small menu print legible to the model while the upload stays under ~600 KB. */
export const LONG_EDGE = 1600;
export const JPEG_QUALITY = 0.9;

export interface MenuPhoto {
  blob: Blob;
  base64: string;
  width: number;
  height: number;
  /** small object URL for the "What was sent" thumbnail */
  thumbUrl: string;
}

export function fitLongEdge(w: number, h: number, max = LONG_EDGE): { width: number; height: number } {
  const scale = Math.min(1, max / Math.max(w, h));
  return { width: Math.max(1, Math.round(w * scale)), height: Math.max(1, Math.round(h * scale)) };
}

export async function toMenuPhoto(file: Blob): Promise<MenuPhoto> {
  const bitmap = await createImageBitmap(file, { imageOrientation: "from-image" });
  const { width, height } = fitLongEdge(bitmap.width, bitmap.height);
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("no 2d canvas");
  ctx.fillStyle = "#fff";
  ctx.fillRect(0, 0, width, height);
  ctx.drawImage(bitmap, 0, 0, width, height);
  bitmap.close();
  const blob = await new Promise<Blob>((resolve, reject) =>
    canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("toBlob failed"))), "image/jpeg", JPEG_QUALITY));
  return { blob, base64: await blobToBase64(blob), width, height, thumbUrl: URL.createObjectURL(blob) };
}

async function blobToBase64(b: Blob): Promise<string> {
  const bytes = new Uint8Array(await b.arrayBuffer());
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}
