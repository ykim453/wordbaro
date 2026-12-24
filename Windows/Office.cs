using System;
using System.Xml;
using System.Xml.Linq;
using System.Linq;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Globalization;
using System.Text.RegularExpressions;
using System.Text;

namespace WordBaro {
    // 본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
    internal static class Numbers {
        public static string Format(string raw,int style,string format,bool date1904) {
            double val;
            if(!Double.TryParse(raw,NumberStyles.Float,CultureInfo.InvariantCulture,out val)||Double.IsNaN(val)||Double.IsInfinity(val))return raw;
            string fmt=Regex.Replace(format??"",@"(""[^""]*""|\\.|\[[^\]]*\])","").ToLowerInvariant();
            bool date=(style>=14 && style<=17)||style==22||(style>=27 && style<=36)||(style>=50 && style<=58)||Regex.IsMatch(fmt,"[yd]");
            bool time=(style>=18&&style<=22)||(style>=45&&style<=47)||Regex.IsMatch(fmt,"[hs]");
            if((date||time)&&val>=0&&val<2957000){
                DateTime start=date1904?new DateTime(1904,1,1):new DateTime(1899,12,val<60?31:30);
                DateTime dt=start.AddSeconds(Math.Round(val*86400));
                return dt.ToString(date?(time?"yyyy-MM-dd HH:mm:ss":"yyyy-MM-dd"):"HH:mm:ss",CultureInfo.InvariantCulture);
            }
            if(style==9 || style==10 || fmt.Contains("%")){
                int places=style==10?2:Math.Min(10,Regex.Match(fmt,@"\.([0#]+)%").Groups[1].Value.Length);
                return (val*100).ToString("F"+places,CultureInfo.InvariantCulture)+"%";
            }
            return raw;
        }
    }
    internal static partial class Office {
        static IEnumerable<XElement> Nodes(this XContainer x,string tag){return x==null?Enumerable.Empty<XElement>():x.Descendants().Where(n=>n.Name.LocalName==tag);}
        static string Attr(this XElement e,string tag,string fallback=""){
            return e==null?fallback:e.Attributes().Where(x=>x.Name.LocalName==tag).Select(x=>x.Value).FirstOrDefault()??fallback;
        }
        static int N(string x,int fallback=0){int n;return Int32.TryParse(x,out n)?n:fallback;}
        partial class Package {
            Dictionary<string,ZipArchiveEntry> files=new Dictionary<string,ZipArchiveEntry>(StringComparer.OrdinalIgnoreCase);
            long budget=24000000;
            public IEnumerable<string> Names{get{return files.Keys;}}
            public Package(ZipArchive a){
                if(a.Entries.Count>10000)throw new InvalidDataException("파일 안의 항목 수가 너무 많아요.");
                foreach(var entry in a.Entries)files[entry.FullName]=entry;
            }
            public XDocument Xml(string path,bool optional=false){
                ZipArchiveEntry entry;
                if(!files.TryGetValue(path,out entry)){
                    if(optional)return new XDocument();
                    throw new InvalidDataException("문서 내용을 찾지 못했어요.");
                }
                if(entry.Length>12582912||(budget-=entry.Length)<0)throw new InvalidDataException("문서가 너무 커요.");
                var cfg=new XmlReaderSettings{XmlResolver=null,DtdProcessing=DtdProcessing.Prohibit,MaxCharactersInDocument=12582912};
                using(var input=entry.Open())
                using(var r=XmlReader.Create(input,cfg)){return XDocument.Load(r,LoadOptions.PreserveWhitespace);}
            }
        }
        public static void Read(string path,Document doc){
            using(var zip=ZipFile.OpenRead(path)){
                var p=new Package(zip);
                string ext=Path.GetExtension(path).ToLowerInvariant();
                if(ext==".docx")Paragraphs(p.Xml("word/document.xml"),doc);
                if(ext==".hwpx")foreach(var n in p.Names.Where(s=>Regex.IsMatch(s,@"^contents/section\d+\.xml$",RegexOptions.IgnoreCase)).OrderBy(s=>N(Regex.Match(s,@"\d+").Value)))Paragraphs(p.Xml(n),doc);
                if(ext==".xlsx")Workbook(p,doc);
                if(ext==".pptx")Presentation(p,doc);
            }
        }
        static void Paragraphs(XDocument x,Document doc){
            var sb=new StringBuilder();
            foreach(var p in x.Nodes("p")){
                sb.Clear();
                foreach(var node in p.DescendantNodes()){
                    if(node is XText && node.Parent!=null && node.Parent.Name.LocalName=="t" && node.Ancestors().FirstOrDefault(n=>n.Name.LocalName=="p")==p && !node.Ancestors().Any(n=>n.Name.LocalName=="del"))sb.Append(((XText)node).Value);
                    if(node is XElement){
                        switch(((XElement)node).Name.LocalName){case "tab":sb.Append("    ");break;case "br":case "lineBreak":case "cr":sb.AppendLine();break;}
                    }
                }
                doc.Append(sb.ToString());
            }
        }
        static string Inline(XContainer n){return String.Concat(n.Nodes("t").Where(e=>e.Parent.Name.LocalName!="rPh").Select(e=>e.Value));}
        static int Column(string r,int fallback){
            int n=0;
            foreach(char ch in r.ToUpperInvariant()){
                if(ch<'A'||ch>'Z')break;
                n=n*26+ch-'A'+1;if(n>16384)throw new InvalidDataException("열이 너무 많아요.");
            }
            return n==0?fallback:n-1;
        }
        static void Workbook(Package p, Document doc){
            var wb=p.Xml("xl/workbook.xml");
            string date=wb.Nodes("workbookPr").FirstOrDefault().Attr("date1904");
            var rels=new Dictionary<string,string>();
            foreach(var r in p.Xml("xl/_rels/workbook.xml.rels",true).Nodes("Relationship")){
                string target=r.Attr("Target"); if(r.Attr("TargetMode")=="External"||target.Contains(":"))continue;
                rels[r.Attr("Id")]=target.StartsWith("/")?target.TrimStart('/'):"xl/"+target;
            }
            var shared=p.Xml("xl/sharedStrings.xml",true).Nodes("si").Select(Inline).ToList();
            var styles=p.Xml("xl/styles.xml",true);var formats=new Dictionary<int,string>();
            foreach(var f in styles.Nodes("numFmt"))formats[N(f.Attr("numFmtId"))]=f.Attr("formatCode");
            var xf=styles.Nodes("cellXfs").FirstOrDefault().Nodes("xf").Select(e=>N(e.Attr("numFmtId"))).ToList();
            int order=0;
            foreach(var node in wb.Nodes("sheet")){
                order++;if(node.Attr("state","visible")!="visible")continue;
                string part;
                if(!rels.TryGetValue(node.Attr("id"),out part))part="xl/worksheets/sheet"+order+".xml";
                if(!part.StartsWith("xl/worksheets/",StringComparison.OrdinalIgnoreCase))continue;
                var sheet=new Sheet(node.Attr("name","시트 "+order)); doc.Sheets.Add(sheet);
                int i=0;
                foreach(var row in p.Xml(part).Nodes("row")){
                    i=N(row.Attr("r"),i+1);
                    if(row.Attr("hidden")=="1"||row.Attr("hidden")=="true")continue;
                    int col=-1;
                    foreach(var c in row.Elements().Where(e=>e.Name.LocalName=="c")){
                        col=Column(c.Attr("r"),col+1);
                        string value=c.Nodes("v").Select(v=>v.Value).FirstOrDefault()??"";
                        switch(c.Attr("t","n")){
                            case "s":int si=N(value,-1);value=si>=0&&si<shared.Count?shared[si]:"";break;
                            case "inlineStr":value=Inline(c);break;
                            case "b":value=value=="1"?"TRUE":"FALSE";break;
                            case "n":
                                int style=N(c.Attr("s"));int format=style>=0&&style<xf.Count?xf[style]:0;
                                string text;formats.TryGetValue(format,out text);
                                value=Numbers.Format(value,format,text,date=="1"||date=="true");break;
                        }
                        if(value.Length==0){var formula=c.Nodes("f").FirstOrDefault();if(formula!=null&&formula.Value!="")value="="+formula.Value;}
                        sheet.Put(i,col,value);
                    }
                }
            }
        }
    }
}
