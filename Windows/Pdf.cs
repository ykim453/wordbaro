using System;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Media.Imaging;
using Windows.Data.Pdf;
using Windows.Foundation;
using Windows.Storage.Streams;

namespace WordBaro
{
    // Keep an immutable in-memory copy while displaying the current PDF.
    internal sealed class NativePdf : IDisposable
    {
        private InMemoryRandomAccessStream input;
        private PdfDocument pdf;
        // Adapt WinRT completion to a task without depending on the full Windows SDK.
        static Task<T> Finish<T>(IAsyncOperation<T> op)
        {
            var done = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
            op.Completed = (o, state) => {
                try { done.TrySetResult(o.GetResults()); }
                catch (Exception e) { done.TrySetException(e); }
            };
            return done.Task;
        }
        static Task Finish(IAsyncAction op)
        {
            var done = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            op.Completed = (o, state) => {
                try { o.GetResults(); done.TrySetResult(true); }
                catch (Exception e) { done.TrySetException(e); }
            };
            return done.Task;
        }
        public int Count { get { return (int)pdf.PageCount; } }
        public static async Task<NativePdf> Load(byte[] bytes)
        {
            var p = new NativePdf { input = new InMemoryRandomAccessStream() };
            try
            {
                using (var output = p.input.GetOutputStreamAt(0))
                using (var writer = new DataWriter(output))
                {
                    writer.WriteBytes(bytes);
                    await Finish(writer.StoreAsync());
                    writer.DetachStream();
                }
                p.input.Seek(0);
                p.pdf = await Finish(PdfDocument.LoadFromStreamAsync(p.input));
                if (p.Count == 0) throw new InvalidDataException("표시할 PDF 페이지가 없어요.");
                return p;
            }
            catch { p.Dispose(); throw; }
        }
        public async Task<byte[]> Render(int number, double width)
        {
            using (var page = pdf.GetPage((uint)number))
            using (var stream = new InMemoryRandomAccessStream())
            {
                double ratio = page.Size.Height / Math.Max(1, page.Size.Width);
                if (ratio <= 0 || double.IsNaN(ratio) || double.IsInfinity(ratio))
                    throw new InvalidDataException("이 페이지의 크기를 확인할 수 없어요.");
                double pixels = Math.Max(1, Math.Min(Math.Min(3600, width), Math.Min(4800 / ratio, Math.Sqrt(9500000 / ratio))));
                var options = new PdfPageRenderOptions { DestinationWidth = (uint)pixels, DestinationHeight = (uint)Math.Max(1, pixels * ratio) };
                await Finish(page.RenderToStreamAsync(stream,options));
                stream.Seek(0);
                using (var reader = new DataReader(stream.GetInputStreamAt(0)))
                {
                    uint length = (uint)stream.Size;
                    await Finish(reader.LoadAsync(length));
                    byte[] data = new byte[length];
                    reader.ReadBytes(data);
                    return data;
                }
            }
        }
        public void Dispose() { pdf = null; if (input != null) input.Dispose(); input = null; }
    }
}
