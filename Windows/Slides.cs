using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Media.Imaging;
using System.Xml.Linq;

namespace WordBaro {
    // Reflow slide text for reading. Never launch embedded objects, links or macros.
    internal sealed class Slide {
        public string Title="", Body="";
        public readonly List<byte[]> Pictures=new List<byte[]>();
        readonly StringBuilder lines=new StringBuilder();
        public void Add(string text,bool heading=false){
            if(String.IsNullOrWhiteSpace(text))return;
            text=text.Trim();
            if(lines.Length+Title.Length+text.Length>300000)
                throw new InvalidDataException("한 슬라이드에 글이 너무 많아요.");
            if(heading&&Title.Length==0){Title=text;return;}
            if(lines.Length>0)lines.AppendLine().AppendLine();
            lines.Append(text);
        }
        public void Save(Document doc){
            if(doc.Slides.Count>=2000 || (doc.SlideChars+=Title.Length+lines.Length)>3000000)
                throw new InvalidDataException("슬라이드 수나 글자 수가 너무 많아요.");
            Body=lines.ToString();
            lines.Clear();
            doc.Slides.Add(this);
        }
        public static BitmapImage Preview(byte[] bytes){
            // Decode only the visible slide and cap the decoded size of each picture.
            try{
                using(var source=new MemoryStream(bytes,false)){
                    const BitmapCreateOptions flags=BitmapCreateOptions.IgnoreColorProfile;
                    var frame=BitmapFrame.Create(source,flags,BitmapCacheOption.None);
                    int w=frame.PixelWidth,h=frame.PixelHeight;
                    if(w<1||h<1||w>16000||h>16000||(long)w*h>24000000)return null;
                    var image=new BitmapImage();
                    image.BeginInit();
                    image.StreamSource=new MemoryStream(bytes,false);
                    image.CreateOptions=flags;
                    image.CacheOption=BitmapCacheOption.OnLoad;
                    if(w>=h)image.DecodePixelWidth=Math.Min(w,1200);
                    else image.DecodePixelHeight=Math.Min(h,1200);
                    image.EndInit();
                    image.Freeze();
                    return image;
                }
            }catch(Exception){return null;} // One broken picture must not hide the text.
        }
    }

    internal static partial class Legacy {
        static void ReadPpt(Storage storage,Document doc){
            byte[] user=Get(storage,"Current User",true);
            if(user!=null&&user.Length>=20&&I(user,12)==unchecked((int)0xf3d1c4df))throw Locked();
            new PptReader(Get(storage,"PowerPoint Document")).Read(doc,user);
        }

        // [MS-PPT] sections 2.3 and 2.4. A file may retain multiple generations of
        // a slide. Resolve the latest edit directory before walking the slide list.
        sealed class PptReader {
            readonly byte[] bytes;
            readonly Dictionary<int,int> offsets=new Dictionary<int,int>();
            int budget=550000;
            public PptReader(byte[] data){bytes=data;}
            struct Record {public int Type,Instance,Start,End;}
            Record At(int start,int end){
                if(--budget<0)throw Limit();
                if(start<0||end>bytes.Length||start>end-8)throw Broken();
                int size=I(bytes,start+4);
                if(size<0||size>end-start-8)throw Broken();
                return new Record{Type=U(bytes,start+2),Instance=U(bytes,start)>>4,Start=start+8,End=start+8+size};
            }
            IEnumerable<Record> Children(Record parent){
                int cursor=parent.Start;
                while(cursor<=parent.End-8){
                    var next=At(cursor,parent.End);
                    cursor=next.End;
                    yield return next;
                }
            }
            Record CurrentDocument(int editOffset){
                int docId=0;
                while(editOffset!=0){
                    var edit=At(editOffset,bytes.Length);
                    if(edit.Type!=4085||edit.End-edit.Start<28)throw Broken();
                    if(docId==0)docId=I(bytes,edit.Start+16);
                    int previous=I(bytes,edit.Start+8);
                    if(previous<0||previous>=editOffset)throw Broken();
                    var directory=At(I(bytes,edit.Start+12),editOffset);
                    if(directory.Type!=6001&&directory.Type!=6002)throw Broken();
                    for(int p=directory.Start;p<=directory.End-4;){
                        uint header=(uint)I(bytes,p);
                        int id=(int)(header&0xfffff),count=(int)(header>>20);
                        p+=4;
                        if(count<1||count>(directory.End-p)/4)throw Broken();
                        if((budget-=count)<0)throw Limit();
                        for(int i=0;i<count;i++,p+=4){
                            if(!offsets.ContainsKey(id+i))offsets[id+i]=I(bytes,p);
                        }
                    }
                    editOffset=previous;
                }
                int position;
                if(!offsets.TryGetValue(docId,out position))throw Broken();
                var root=At(position,bytes.Length);
                if(root.Type!=1000)throw Broken();
                return root;
            }
            void Text(Record r,Slide slide,ref bool title){
                int size=r.End-r.Start;
                if(r.Type==3999&&size>=4){ // TextHeaderAtom
                    int kind=I(bytes,r.Start);
                    title=kind==0||kind==6;
                }
                if(r.Type!=4000&&r.Type!=4008)return;
                if(size>600000)throw Limit();
                string s=r.Type==4000?Wide(bytes,r.Start,size/2):Encoding.GetEncoding(28591).GetString(bytes,r.Start,size);
                slide.Add(s.TrimEnd('\0').Replace("\r\n","\n").Replace('\r','\n').Replace('\v','\n'),title);
                title=false;
            }
            void ShapeText(Record container,Slide slide,int depth){
                if(depth>24)throw Limit();
                bool title=false;
                foreach(var r in Children(container)){
                    // PPDrawing, OfficeArt drawing/group/shape containers and client text boxes.
                    if(r.Type==1036||r.Type==0xf002||r.Type==0xf003||r.Type==0xf004||r.Type==0xf00d)
                        ShapeText(r,slide,depth+1);
                    else Text(r,slide,ref title);
                }
            }
            void SaveSlide(Document doc,Slide slide,int id){
                int position;
                if(offsets.TryGetValue(id,out position)){
                    var container=At(position,bytes.Length);
                    if(container.Type!=1006)throw Broken();
                    ShapeText(container,slide,0);
                }
                slide.Save(doc);
            }
            void SlideList(Document doc,Record list){
                Slide slide=null;
                int id=0;
                bool title=false;
                foreach(var r in Children(list)){
                    if(r.Type==1011){ // SlidePersistAtom
                        if(slide!=null)SaveSlide(doc,slide,id);
                        if(r.End-r.Start<4)throw Broken();
                        id=I(bytes,r.Start);
                        slide=new Slide();
                        title=false;
                    }else if(slide!=null)Text(r,slide,ref title);
                }
                if(slide!=null)SaveSlide(doc,slide,id);
            }
            public void Read(Document doc,byte[] user){
                Record root=new Record{Start=0,End=bytes.Length};
                int edit=0;
                if(user!=null){
                    if(user.Length<20||U(user,2)!=4086)throw Broken();
                    edit=I(user,16);
                }else{
                    // Older writers sometimes omit the Current User stream.
                    foreach(var part in Children(root)){
                        if(part.Type==4085)edit=part.Start-8;
                        if(part.Type==1000)root=part;
                    }
                }
                if(edit!=0)root=CurrentDocument(edit);
                foreach(var part in Children(root)){
                    if(part.Type==4080&&part.Instance==0){SlideList(doc,part);return;}
                }
                if(edit==0){
                    foreach(var part in Children(new Record{End=bytes.Length})){
                        if(part.Type!=1006)continue;
                        var slide=new Slide();
                        ShapeText(part,slide,0);
                        slide.Save(doc);
                    }
                }
            }
        }
    }

    internal static partial class Office {
        partial class Package {
            readonly Dictionary<string,byte[]> pictures=new Dictionary<string,byte[]>(StringComparer.OrdinalIgnoreCase);
            long pictureBudget=20*1024*1024;
            public byte[] Picture(string path){
                byte[] bytes;
                if(pictures.TryGetValue(path,out bytes))return bytes;
                ZipArchiveEntry entry;
                if(!files.TryGetValue(path,out entry)||entry.Length<8||entry.Length>6*1024*1024||entry.Length>pictureBudget)return null;
                pictureBudget-=entry.Length;
                try{
                    using(var input=entry.Open())
                    using(var reader=new BinaryReader(input)){
                        bytes=reader.ReadBytes((int)entry.Length);
                    }
                    if(bytes.Length!=entry.Length)return null;
                    if(!(bytes[0]==0xff&&bytes[1]==0xd8&&bytes[2]==0xff)
                        &&BitConverter.ToUInt64(bytes,0)!=0x0a1a0a0d474e5089UL)return null;
                    pictures[path]=bytes;
                    return bytes;
                }catch(InvalidDataException){return null;}
            }
        }
        static Dictionary<string,string> SlideLinks(Package p,string part){
            int pos=part.LastIndexOf('/')+1;
            string dir=part.Substring(0,pos);
            var result=new Dictionary<string,string>();
            foreach(var rel in p.Xml(dir+"_rels/"+part.Substring(pos)+".rels",true).Nodes("Relationship")){
                if(!String.Equals(rel.Attr("TargetMode","Internal"),"Internal",StringComparison.OrdinalIgnoreCase))continue;
                string target=rel.Attr("Target");
                if(target.Length>1024||target.StartsWith("//")||target.Contains(":")||target.Contains("\\"))continue;
                var path=new List<string>();
                foreach(string segment in (target.StartsWith("/")?target:dir+target).Split('/')){
                    if(segment==""||segment==".")continue;
                    if(segment==".."){
                        if(path.Count==0){path.Clear();break;}
                        path.RemoveAt(path.Count-1);
                    }else path.Add(segment);
                }
                result[rel.Attr("Id")]=String.Join("/",path);
            }
            return result;
        }
        static IEnumerable<string> SlideParts(Package p){
            const string manifest="ppt/presentation.xml";
            var presentation=p.Xml(manifest,true);
            if(presentation.Root==null){
                foreach(var path in p.Names.Where(s=>Regex.IsMatch(s,@"^ppt/slides/slide\d+\.xml$",RegexOptions.IgnoreCase))
                    .OrderBy(s=>N(Regex.Match(s,@"\d+").Value)))yield return path;
                yield break;
            }
            var links=SlideLinks(p,manifest);
            // The unqualified numeric id and the relationship r:id are different attributes.
            foreach(var id in presentation.Root.Elements().Where(n=>n.Name.LocalName=="sldIdLst")
                .SelectMany(n=>n.Elements()).Where(n=>n.Name.LocalName=="sldId")){
                var reference=id.Attributes().FirstOrDefault(a=>a.Name.LocalName=="id"&&a.Name.NamespaceName!="");
                string path;
                if(reference==null||!links.TryGetValue(reference.Value,out path)||!path.StartsWith("ppt/slides/",StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("슬라이드의 연결 정보를 읽지 못했어요.");
                yield return path;
            }
        }
        static string SlideParagraph(XElement paragraph){
            var text=new StringBuilder();
            foreach(var run in paragraph.Elements()){
                switch(run.Name.LocalName){
                    case "t":text.Append(run.Value);break;
                    case "r":case "fld":
                        foreach(var t in run.Elements().Where(n=>n.Name.LocalName=="t"))text.Append(t.Value);
                        break;
                    case "br":text.AppendLine();break;
                    case "tab":text.Append("    ");break;
                }
            }
            return text.ToString().Trim();
        }
        static void Presentation(Package p,Document doc){
            foreach(string path in SlideParts(p)){
                var slide=new Slide();
                var xml=p.Xml(path);
                foreach(var item in xml.Descendants()){
                    if(item.Name.LocalName=="tr"){
                        var cells=item.Elements().Where(n=>n.Name.LocalName=="tc")
                            .Select(n=>String.Join(" ",n.Nodes("p").Select(SlideParagraph)));
                        slide.Add(String.Join("   |   ",cells));
                    }else if(item.Name.LocalName=="p"){
                        var shape=item.Parent==null?null:item.Parent.Parent;
                        if(shape!=null&&shape.Name.LocalName=="tc")continue;
                        var info=shape==null?null:shape.Elements().FirstOrDefault(n=>n.Name.LocalName=="nvSpPr");
                        string type=info.Nodes("ph").FirstOrDefault().Attr("type");
                        if(type=="sldNum"||type=="dt"||type=="ftr")continue;
                        slide.Add(SlideParagraph(item),type=="title"||type=="ctrTitle");
                    }
                }
                var ids=xml.Nodes("blip").Select(n=>n.Attr("embed")).Where(id=>id!="").Distinct().Take(12).ToArray();
                if(ids.Length>0){
                    var links=SlideLinks(p,path);
                    foreach(string id in ids){
                        string target;
                        if(!links.TryGetValue(id,out target)||!target.StartsWith("ppt/media/",StringComparison.OrdinalIgnoreCase))continue;
                        var picture=p.Picture(target);
                        if(picture!=null)slide.Pictures.Add(picture);
                        if(slide.Pictures.Count==6)break;
                    }
                }
                slide.Save(doc);
            }
        }
    }
}
