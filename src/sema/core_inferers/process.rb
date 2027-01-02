# @namespace Ruby2Vala.Sema
package "src/ast/RbType.vala"
package "src/ast/IrNodes.vala" 
package "src/sema/call_inferer.vala"

class ProcessCallInferer < CallInferer
  def initialize
    self.description = "Infers Process.pid and auto-imports posix";

    method(:infer).connect {|_,ctx|
      return if ctx.is_stopped

      # x = Object.as?(Object.new) # x = Object.is_as ...
      # FIXME: 
     # _vrefx = Ir::VarRefExpr >> ctx.call.receiver # _vrefx = Ir.VarRefExpr.>> (ctx.call.receiver);
      
      # FIXME: vrefx = Ir::VarRefExpr.is_as ...
      vrefx = Ir::VarRefExpr.as? ctx.call.receiver
      if ((vrefx!=nil) &&
            vrefx.name == "Process" &&
            ctx.call.method_name == "pid" && ctx.call.args.size == 0)
            
        ctx.analyzer.ensure_package("posix");
        ctx.stop(RbType.int64());
      end
      
      if ctx.call.receiver == nil
        if (ctx.call.method_name == "exit" || ctx.call.method_name == "exit!") && ctx.call.args.size <= 1
          ctx.stop(Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::VOID))
          return
        end

        if ctx.call.method_name == "at_exit" && ctx.call.iterator_block != nil && ctx.call.args.size == 0
          bscope = Scope.new(ctx.scope)
          ctx.analyzer.analyze_block(ctx.call.iterator_block, bscope, false)
          ctx.stop(Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::VOID))
          return
        end
      end

    }
  end
end


