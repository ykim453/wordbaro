using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows.Media.Imaging;

namespace WordBaro
{
    // Run WinRT PDF rendering outside the WPF dispatcher. No document paths,
    // network, or temp files are involved. EOF closes the worker on exit.
    internal sealed class Pdf : IDisposable
    {
        Process worker;
        BinaryWriter send;
        BinaryReader receive;
        public int Count { get; private set; }
        const int Marker = 0x50444631;
        public static Task<Pdf> Load(byte[] bytes)
        {
            return Task.Run(delegate{
                var p=new Pdf();
                try{
                    p.worker=Process.Start(new ProcessStartInfo{
                        FileName=Assembly.GetExecutingAssembly().Location, Arguments="--pdf-reader",
                        UseShellExecute=false,CreateNoWindow=true,WindowStyle=ProcessWindowStyle.Hidden,
                        RedirectStandardInput=true,RedirectStandardOutput=true});
                    p.send=new BinaryWriter(p.worker.StandardInput.BaseStream);
                    p.receive=new BinaryReader(p.worker.StandardOutput.BaseStream);
                    p.send.Write(Marker);p.send.Write(bytes.Length);p.send.Write(bytes);p.send.Flush();
                    p.Count=p.receive.ReadInt32();
                    if(p.Count<=0)throw new InvalidDataException("PDF를 열 수 없어요. 암호 또는 파일 상태를 확인해 주세요.");
                    return p;
                }catch{p.Dispose();throw;}
            });
        }
        public Task<BitmapSource> Render(int number,double width)
        {
            return Task.Run<BitmapSource>(delegate{
                send.Write(number);send.Write(width);send.Flush();
                int size=receive.ReadInt32();
                if(size<1||size>64000000)throw new InvalidDataException("PDF 페이지를 표시할 수 없어요.");
                using(var data=new MemoryStream(receive.ReadBytes(size),false)){
                    var image=new BitmapImage();
                    image.BeginInit();image.CacheOption=BitmapCacheOption.OnLoad;
                    image.StreamSource=data;image.EndInit();image.Freeze();return image;
                }
            });
        }
        public void Dispose(){
            try{if(send!=null)send.Dispose();}catch(IOException){}
            try{if(receive!=null)receive.Dispose();}catch(IOException){}
            if(worker!=null)worker.Dispose();
            worker=null;send=null;receive=null;
        }
        public static int Serve(){
            using(var reader=new BinaryReader(Console.OpenStandardInput()))
            using(var writer=new BinaryWriter(Console.OpenStandardOutput())){
                try{
                    if(reader.ReadInt32()!=Marker)return 1;
                    int size=reader.ReadInt32();if(size<=0||size>104857600)return 1;
                    byte[] bytes=reader.ReadBytes(size);if(bytes.Length!=size)return 1;
                    using(var pdf=NativePdf.Load(bytes).GetAwaiter().GetResult()){
                        bytes=null;writer.Write(pdf.Count);writer.Flush();
                        while(true){
                            int number=reader.ReadInt32();double target=reader.ReadDouble();
                            byte[] image;
                            try{image=pdf.Render(number,target).GetAwaiter().GetResult();}
                            catch{writer.Write(0);writer.Flush();continue;}
                            writer.Write(image.Length);writer.Write(image);writer.Flush();
                        }
                    }
                }catch(EndOfStreamException){return 0;}
                catch(IOException){return 0;}
                catch{try{writer.Write(0);writer.Flush();}catch(IOException){}return 1;}
            }
        }
    }
}
