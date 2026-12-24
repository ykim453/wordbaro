using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Reflection;

namespace WordBaro
{
    internal sealed class Sheet
    {
        public readonly string Title;
        public readonly SortedDictionary<int, Dictionary<int,string>> Rows = new SortedDictionary<int, Dictionary<int,string>>();
        public int Columns;
        public int Count;
        public Sheet(string title) { Title=title; }
        public void Put(int row, int col, string value)
        {
            if (String.IsNullOrEmpty(value) || col<0 || row<1) return;
            if (col>=16384 || row>1048576 || ++Count>120000)
                throw new InvalidDataException("이 시트는 미리 보기에 너무 커요.");
            Dictionary<int,string> cells;
            if(!Rows.TryGetValue(row,out cells)) Rows[row] = cells = new Dictionary<int,string>();
            cells[col]=value;
            Columns=Math.Max(Columns,col+1);
        }
        public static string Label(int column)
        {
            string label = "";
            for(int n=column+1;n>0;n=(n-1)/26) label=(char)(65+(n-1)%26)+label;
            return label;
        }
        public override string ToString(){return Title;}
    }

    internal sealed class Document : IDisposable
    {
        public readonly List<Sheet> Sheets = new List<Sheet>();
        public readonly List<Slide> Slides = new List<Slide>();
        public int SlideChars;
        public readonly StringBuilder Body = new StringBuilder();
        public string Text;
        public string FilePath;
        public string Title;
        public string Kind;
        public Pdf Pages;
        public long Bytes;
        public void Append(string text, bool heading=false)
        {
            if(String.IsNullOrWhiteSpace(text)) return;
            if(Body.Length+text.Length>3000000) throw new InvalidDataException("문서 본문이 너무 길어요.");
            if(Body.Length>0)Body.AppendLine().AppendLine();
            Body.Append(text.Trim());
        }
        public static readonly string[] Types={"pdf","hwp","hwpx","doc","docx","xls","xlsx","ppt","pptx"};
        public static async Task<Document> Open(string file)
        {
            bool sample=file==null;
            string kind=sample ? "pdf" : Path.GetExtension(file).TrimStart('.').ToLowerInvariant();
            if(!Types.Contains(kind))throw new InvalidDataException("PDF, 한글, Word, Excel 또는 PowerPoint 파일을 선택해 주세요.");
            var doc=new Document{FilePath=file,Title=sample?"워드바로 사용 안내.pdf":Path.GetFileName(file),Kind=kind};
            if(!sample){
                var info=new FileInfo(file);
                if(!info.Exists)throw new FileNotFoundException();
                doc.Bytes=info.Length;
                if(doc.Bytes<1)throw new InvalidDataException("파일이 비어 있어요.");
                if(doc.Bytes>(kind=="pdf"?100:40)*1024L*1024L)
                    throw new InvalidDataException("PDF는 100MB, 그 외 문서는 40MB까지 미리 볼 수 있어요.");
            }
            if(kind=="pdf"){
                byte[] bytes;
                if (sample) {
                    using(var res=Assembly.GetExecutingAssembly().GetManifestResourceStream("guide.pdf"))
                    using(var mem=new MemoryStream()){res.CopyTo(mem);bytes=mem.ToArray();}
                } else bytes=File.ReadAllBytes(file);
                doc.Bytes=bytes.Length;
                doc.Pages=await Pdf.Load(bytes);
            }
            else{
                if(kind=="docx"||kind=="xlsx"||kind=="hwpx"||kind=="pptx")Office.Read(file,doc);
                else Legacy.Read(file,doc);
                if(doc.Sheets.Count==0 && doc.Slides.Count==0 && doc.Body.Length==0)
                    throw new InvalidDataException("읽을 수 있는 글이 없어요. 그림이나 스캔으로만 된 문서는 원본 앱에서 열어 주세요.");
                if(doc.Sheets.Sum(s=>(long)s.Count)>200000)throw new InvalidDataException("셀 수가 너무 많아 표시할 수 없어요.");
                if(doc.Slides.Count==0 && doc.Sheets.Count==0)doc.Text=doc.Body.ToString();
                doc.Body.Clear();
            }
            return doc;
        }
        public void Dispose(){if(Pages!=null) Pages.Dispose();}
    }

    internal sealed class HistoryItem
    {
        public string Path;
        public bool Star;
        public string Name {get{return System.IO.Path.GetFileName(Path);}}
        public string Kind {get{return System.IO.Path.GetExtension(Path).TrimStart('.').ToUpperInvariant();}}
        public string Place {get{return System.IO.Path.GetDirectoryName(Path);}}
    }
    internal sealed class History
    {
        readonly string store;
        public readonly List<HistoryItem> Items = new List<HistoryItem>();
        public History(string storePath)
        {
            store=storePath;
            if(String.IsNullOrEmpty(store)||!File.Exists(store))return;
            try{
                foreach(string record in File.ReadLines(store,Encoding.UTF8).Take(50)){
                    if(record.Length<4 || record[1]!='\t')continue;
                    var path=record.Substring(2);
                    if(Path.IsPathRooted(path))Items.Add(new HistoryItem{Path=path,Star=record[0]=='1'});
                }
            }catch(Exception){Items.Clear();}
        }
        public HistoryItem Find(string path)
        {
            return Items.FirstOrDefault(i=>String.Equals(i.Path,path,StringComparison.OrdinalIgnoreCase));
        }
        public void Visit(string path)
        {
            if(path==null)return;
            var item=Find(path)??new HistoryItem{Path=path};
            Items.Remove(item);
            Items.Insert(0,item);
            if(Items.Count>50) Items.RemoveAt(Items.Count-1);
            Save();
        }
        public void Save()
        {
            if(String.IsNullOrEmpty(store))return;
            Directory.CreateDirectory(Path.GetDirectoryName(store));
            if(Items.Count==0){if(File.Exists(store))File.Delete(store);return;}
            File.WriteAllLines(store,Items.Select(i=>(i.Star?"1":"0")+"\t"+i.Path),Encoding.UTF8);
        }
    }
}
