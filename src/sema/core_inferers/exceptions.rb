# @namespace Ruby2Vala.Sema
package "src/ast/RbType.vala"
package "src/ast/IrNodes.vala" 
package "src/sema/call_inferer.vala"

class ExceptionCallInferer < CallInferer
  def initialize
    self.description = "Exception call inferer"
    
    method(:infer).connect {|_,ctx| # |ctx| no different :(
      return if ctx.is_stopped? # bare, is_stopped, no different :(

      if (ctx.recv_type != nil && ctx.recv_type.kind == TypeKind::CLASS && # :: not . !
          ctx.recv_type.class_name == "GLib.Error" &&
          ctx.call.method_name == "message" && ctx.call.args.size == 0)
    
        ctx.stop(RbType.string());
    
        return;
      end
    }
  end
end
